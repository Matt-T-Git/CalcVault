import Foundation

@Observable
@MainActor
final class CalculatorEngine {
    /// Big readout: the running total of everything entered so far.
    var display: String = "0"
    /// Small line above: the expression exactly as typed, including digits in progress.
    var expressionHint: String = ""

    enum Operation: String {
        case add = "+"
        case subtract = "−"
        case multiply = "×"
        case divide = "÷"
    }

    private enum Token {
        case number(Double)
        case op(Operation)
    }

    private var tokens: [Token] = []
    /// Digits being typed right now, kept as text so "0." and trailing zeros survive.
    private var entry: String?
    private var isShowingResult = false
    private var repeatOperation: Operation?
    private var repeatOperand: Double?

    func inputDigit(_ digit: String) {
        Haptics.keyTap()
        if isShowingResult { startFresh() }

        var next = entry ?? ""
        if next == "0" { next = "" }
        if next == "-0" { next = "-" }
        guard next.filter(\.isNumber).count < 12 else { return }
        entry = next + digit
        refresh()
    }

    func inputDecimal() {
        Haptics.keyTap()
        if isShowingResult { startFresh() }

        var next = entry ?? "0"
        if next.isEmpty || next == "-" { next += "0" }
        if !next.contains(".") { next += "." }
        entry = next
        refresh()
    }

    func clear() {
        Haptics.operatorTap()
        startFresh()
        repeatOperation = nil
        repeatOperand = nil
        refresh()
    }

    func toggleSign() {
        Haptics.keyTap()
        if let current = entry {
            entry = current.hasPrefix("-") ? String(current.dropFirst()) : "-" + current
        } else if let value = lastNumber() {
            replaceLastNumber(-value)
        }
        refresh()
    }

    func percent() {
        Haptics.keyTap()
        if let current = entry, let value = Double(current) {
            entry = format(value / 100)
        } else if let value = lastNumber() {
            replaceLastNumber(value / 100)
        }
        refresh()
    }

    func setOperation(_ op: Operation) {
        Haptics.operatorTap()
        isShowingResult = false
        commitEntry()

        if tokens.isEmpty {
            tokens = [.number(0)]
        }
        // Tapping a second operator swaps it rather than stacking.
        if case .op = tokens.last {
            tokens.removeLast()
        }
        tokens.append(.op(op))
        refresh()
    }

    func equals() {
        Haptics.operatorTap()
        commitEntry()

        // Pressing = on a bare number, or again after a result, repeats the last operation.
        if tokens.count < 3 {
            if let value = lastNumber(), let op = repeatOperation, let operand = repeatOperand {
                let text = "\(format(value)) \(op.rawValue) \(format(operand))"
                finish(result: apply(op, lhs: value, rhs: operand), expression: text)
            } else {
                isShowingResult = true
                expressionHint = ""
                display = runningTotalText()
            }
            return
        }

        if case .number(let rhs) = tokens[tokens.count - 1], case .op(let op) = tokens[tokens.count - 2] {
            repeatOperation = op
            repeatOperand = rhs
        }
        finish(result: evaluate(tokens), expression: expressionText())
    }

    private func finish(result: Double?, expression: String) {
        expressionHint = expression.isEmpty ? "" : expression + " ="
        entry = nil
        isShowingResult = true
        tokens = [.number(result ?? 0)]
        display = result.map(format) ?? "Error"
    }

    private func startFresh() {
        tokens = []
        entry = nil
        expressionHint = ""
        isShowingResult = false
    }

    private func refresh() {
        expressionHint = expressionText()
        display = runningTotalText()
    }

    /// Tokens plus the in-progress entry, kept well formed so two numbers never sit adjacent.
    private func workingTokens() -> [Token] {
        var working = tokens
        guard let entry, let value = Double(entry) else { return working }
        if case .number = working.last {
            working[working.count - 1] = .number(value)
        } else {
            working.append(.number(value))
        }
        return working
    }

    private func commitEntry() {
        guard let entry, let value = Double(entry) else { return }
        self.entry = nil
        if case .number = tokens.last {
            tokens[tokens.count - 1] = .number(value)
        } else {
            tokens.append(.number(value))
        }
    }

    private func expressionText() -> String {
        let working = workingTokens()
        // Nothing to show until an operator makes it an actual expression.
        guard working.contains(where: { if case .op = $0 { true } else { false } }) else { return "" }

        var parts = tokens.map { token -> String in
            switch token {
            case .number(let value): format(value)
            case .op(let op): op.rawValue
            }
        }
        if let entry {
            if case .number = tokens.last { parts.removeLast() }
            parts.append(entry)
        }
        return parts.joined(separator: " ")
    }

    private func runningTotalText() -> String {
        // Mid-entry with no operator yet: echo the keystrokes so "0." and trailing zeros show.
        if tokens.isEmpty, let entry { return entry }

        let working = workingTokens()
        guard !working.isEmpty else { return "0" }
        guard let result = evaluate(working) else { return "Error" }
        return format(result)
    }

    private func lastNumber() -> Double? {
        for token in workingTokens().reversed() {
            if case .number(let value) = token { return value }
        }
        return nil
    }

    private func replaceLastNumber(_ value: Double) {
        for index in tokens.indices.reversed() {
            if case .number = tokens[index] {
                tokens[index] = .number(value)
                return
            }
        }
    }

    private func evaluate(_ tokens: [Token]) -> Double? {
        var items = tokens
        // A trailing operator is not an error: "7 ×" is still just 7.
        if case .op = items.last { items.removeLast() }

        guard let first = items.first, case .number(let seed) = first else { return nil }

        // × and ÷ are folded on the way through, so they bind tighter than + and −,
        // matching the stock calculator.
        var values: [Double] = [seed]
        var operations: [Operation] = []
        var index = 1
        while index + 1 < items.count {
            guard case .op(let op) = items[index], case .number(let value) = items[index + 1] else { break }
            if op == .multiply || op == .divide {
                guard let folded = apply(op, lhs: values.removeLast(), rhs: value) else { return nil }
                values.append(folded)
            } else {
                operations.append(op)
                values.append(value)
            }
            index += 2
        }

        var result = values[0]
        for (offset, op) in operations.enumerated() {
            guard let next = apply(op, lhs: result, rhs: values[offset + 1]) else { return nil }
            result = next
        }
        return result
    }

    private func apply(_ op: Operation, lhs: Double, rhs: Double) -> Double? {
        switch op {
        case .add: lhs + rhs
        case .subtract: lhs - rhs
        case .multiply: lhs * rhs
        case .divide: rhs == 0 ? nil : lhs / rhs
        }
    }

    private func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        if value.rounded() == value, abs(value) < 1e12 {
            return String(Int(value))
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 8
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
