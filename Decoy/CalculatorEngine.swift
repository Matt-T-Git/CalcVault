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
        case power = "^"
        case modulo = "mod"
    }

    enum AngleUnit: Equatable {
        case radians
        case degrees
    }

    enum UnaryOperation: Equatable {
        case square
        case cube
        case squareRoot
        case cubeRoot
        case reciprocal
        case exponential
        case tenPower
        case naturalLog
        case commonLog
        case sine
        case cosine
        case tangent
        case factorial
        case hyperbolicSine
        case hyperbolicCosine
        case hyperbolicTangent
        case absolute
    }

    private enum Token {
        case number(Double)
        case op(Operation)
    }

    private var tokens: [Token] = []
    /// Digits being typed right now, kept as text so "0." and trailing zeros survive.
    private var entry: String?
    /// Numeric value for the current entry. Generated values stay full precision even
    /// when `entry` contains a rounded presentation string.
    private var entryValue: Double?
    private var exponentEntry = false
    private var isShowingResult = false
    private var repeatOperation: Operation?
    private var repeatOperand: Double?

    var clearButtonTitle: String {
        if isShowingResult || (entry == nil && tokens.isEmpty) {
            return "AC"
        }
        return "C"
    }

    func inputDigit(_ digit: String) {
        Haptics.keyTap()
        if isShowingResult { startFresh() }

        var next = entry ?? ""
        if next == "0" { next = "" }
        if next == "-0" { next = "-" }
        guard next.filter(\.isNumber).count < 12 else { return }
        entry = next + digit
        entryValue = Double(entry ?? "")
        if exponentEntry { exponentEntry = false }
        refresh()
    }

    func inputDecimal() {
        Haptics.keyTap()
        if isShowingResult { startFresh() }

        guard !exponentEntry else { return }
        var next = entry ?? "0"
        if next.isEmpty || next == "-" { next += "0" }
        if !next.contains(".") { next += "." }
        entry = next
        entryValue = Double(next)
        refresh()
    }

    func inputExponent() {
        Haptics.keyTap()
        if isShowingResult { startFresh() }

        var next = entry ?? "0"
        guard !next.contains("e"), !next.contains("E") else { return }
        if next.isEmpty || next == "-" { next += "0" }
        entry = next + "e"
        entryValue = nil
        exponentEntry = true
        refresh()
    }

    func random() {
        Haptics.keyTap()
        if isShowingResult { startFresh() }
        let value = Double.random(in: 0..<1)
        entry = format(value)
        entryValue = value
        exponentEntry = false
        refresh()
    }

    func backspace() {
        Haptics.keyTap()
        guard !isShowingResult else { return }

        if let current = entry {
            let next = current.count > 1 ? String(current.dropLast()) : nil
            entry = next
            entryValue = next.flatMap(Double.init)
            exponentEntry = next?.hasSuffix("e") == true
        } else if case .op = tokens.last {
            tokens.removeLast()
        } else if tokens.count == 1, case .number(let value) = tokens[0] {
            tokens.removeAll()
            let current = format(value)
            entry = current.count > 1 ? String(current.dropLast()) : nil
            entryValue = entry.flatMap(Double.init)
            exponentEntry = false
        }
        refresh()
    }

    func clear() {
        Haptics.operatorTap()
        startFresh()
        repeatOperation = nil
        repeatOperand = nil
        refresh()
    }

    func clearButtonPressed() {
        Haptics.operatorTap()
        if clearButtonTitle == "C", entry != nil {
            entry = nil
            entryValue = nil
            exponentEntry = false
            refresh()
        } else {
            clear()
        }
    }

    func toggleSign() {
        Haptics.keyTap()
        if let current = entry {
            entry = current.hasPrefix("-") ? String(current.dropFirst()) : "-" + current
            entryValue = Double(entry ?? "")
        } else if let value = lastNumber() {
            replaceLastNumber(-value)
        }
        refresh()
    }

    func percent() {
        Haptics.keyTap()
        if let currentValue = entryValue {
            let value = currentValue / 100
            entry = format(value)
            entryValue = value
        } else if let value = lastNumber() {
            replaceLastNumber(value / 100)
        }
        refresh()
    }

    func inputConstant(_ value: Double) {
        Haptics.keyTap()
        if isShowingResult { startFresh() }
        entry = format(value)
        entryValue = value
        exponentEntry = false
        refresh()
    }

    func applyUnary(
        _ operation: UnaryOperation,
        inverse: Bool = false,
        angleUnit: AngleUnit = .radians
    ) {
        Haptics.operatorTap()
        guard let value = entryValue ?? lastNumber() else { return }

        let result: Double?
        switch operation {
        case .square:
            result = inverse ? (value >= 0 ? sqrt(value) : nil) : value * value
        case .cube:
            result = inverse ? cbrt(value) : value * value * value
        case .squareRoot:
            result = inverse ? cbrt(value) : (value >= 0 ? sqrt(value) : nil)
        case .cubeRoot:
            result = inverse ? value * value * value : cbrt(value)
        case .reciprocal:
            result = value == 0 ? nil : 1 / value
        case .exponential:
            result = inverse ? (value > 0 ? log(value) : nil) : exp(value)
        case .tenPower:
            result = inverse ? (value > 0 ? log10(value) : nil) : pow(10, value)
        case .naturalLog:
            result = inverse ? exp(value) : (value > 0 ? log(value) : nil)
        case .commonLog:
            result = inverse ? pow(10, value) : (value > 0 ? log10(value) : nil)
        case .sine:
            result = trig(value, inverse: inverse, unit: angleUnit, forward: Foundation.sin, inverseFunction: Foundation.asin)
        case .cosine:
            result = trig(value, inverse: inverse, unit: angleUnit, forward: Foundation.cos, inverseFunction: Foundation.acos)
        case .tangent:
            result = trig(value, inverse: inverse, unit: angleUnit, forward: Foundation.tan, inverseFunction: Foundation.atan)
        case .factorial:
            result = factorial(value)
        case .hyperbolicSine:
            result = inverse ? Foundation.asinh(value) : Foundation.sinh(value)
        case .hyperbolicCosine:
            result = inverse ? Foundation.acosh(value) : Foundation.cosh(value)
        case .hyperbolicTangent:
            result = inverse ? Foundation.atanh(value) : Foundation.tanh(value)
        case .absolute:
            result = abs(value)
        }

        guard let result, result.isFinite else {
            entry = nil
            entryValue = nil
            tokens = [.number(0)]
            display = "Error"
            expressionHint = ""
            isShowingResult = true
            return
        }

        if entry != nil {
            entry = format(result)
            entryValue = result
            isShowingResult = false
        } else {
            replaceLastNumber(result)
            isShowingResult = tokens.count == 1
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
        entryValue = nil
        exponentEntry = false
        isShowingResult = true
        tokens = [.number(result ?? 0)]
        display = result.map(format) ?? "Error"
    }

    private func startFresh() {
        tokens = []
        entry = nil
        entryValue = nil
        exponentEntry = false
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
        guard let value = entryValue else { return working }
        if case .number = working.last {
            working[working.count - 1] = .number(value)
        } else {
            working.append(.number(value))
        }
        return working
    }

    private func commitEntry() {
        guard entry != nil, let value = entryValue else { return }
        self.entry = nil
        entryValue = nil
        exponentEntry = false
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
        if tokens.isEmpty, let entry {
            if (entry.contains("e") || entry.contains("E")), let entryValue {
                return format(entryValue)
            }
            return entry
        }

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
            if op == .multiply || op == .divide || op == .power || op == .modulo {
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
        case .power: pow(lhs, rhs)
        case .modulo: rhs == 0 ? nil : lhs.truncatingRemainder(dividingBy: rhs)
        }
    }

    private func trig(
        _ value: Double,
        inverse: Bool,
        unit: AngleUnit,
        forward: (Double) -> Double,
        inverseFunction: (Double) -> Double
    ) -> Double? {
        if inverse {
            let result = inverseFunction(value)
            return unit == .degrees ? result * 180 / Double.pi : result
        }
        let radians = unit == .degrees ? value * Double.pi / 180 : value
        return forward(radians)
    }

    private func factorial(_ value: Double) -> Double? {
        guard value >= 0, value.rounded() == value, value <= 170 else { return nil }
        if value == 0 { return 1 }
        return (1...Int(value)).reduce(1) { result, next in
            result * Double(next)
        }
    }

    private func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        if value.rounded() == value, abs(value) < 1e12 {
            return String(Int(value))
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = 16
        formatter.minimumSignificantDigits = 1
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
