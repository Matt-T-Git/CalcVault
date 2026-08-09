import Foundation

@Observable
@MainActor
final class CalculatorEngine {
    var display: String = "0"
    var expressionHint: String = ""

    private var accumulator: Double?
    private var pendingOperation: Operation?
    private var shouldResetDisplay = false
    private var lastOperand: Double?
    private var lastOperation: Operation?

    enum Operation: String {
        case add = "+"
        case subtract = "−"
        case multiply = "×"
        case divide = "÷"
        case equals = "="
    }

    func inputDigit(_ digit: String) {
        Haptics.keyTap()
        if shouldResetDisplay || display == "0" || display == "Error" {
            display = digit
            shouldResetDisplay = false
        } else if display.count < 12 {
            display += digit
        }
    }

    func inputDecimal() {
        Haptics.keyTap()
        if shouldResetDisplay || display == "Error" {
            display = "0."
            shouldResetDisplay = false
            return
        }
        if !display.contains(".") {
            display += "."
        }
    }

    func clear() {
        Haptics.operatorTap()
        display = "0"
        expressionHint = ""
        accumulator = nil
        pendingOperation = nil
        shouldResetDisplay = false
        lastOperand = nil
        lastOperation = nil
    }

    func toggleSign() {
        Haptics.keyTap()
        guard display != "Error", let value = Double(display) else { return }
        display = format(-value)
    }

    func percent() {
        Haptics.keyTap()
        guard display != "Error", let value = Double(display) else { return }
        display = format(value / 100)
    }

    func setOperation(_ op: Operation) {
        Haptics.operatorTap()
        guard let value = Double(display), display != "Error" else { return }

        if let pending = pendingOperation, let acc = accumulator, !shouldResetDisplay {
            let result = apply(pending, lhs: acc, rhs: value)
            display = format(result)
            accumulator = result
        } else {
            accumulator = value
        }

        pendingOperation = op
        expressionHint = "\(format(accumulator ?? 0)) \(op.rawValue)"
        shouldResetDisplay = true
    }

    func equals() {
        Haptics.operatorTap()
        guard display != "Error" else { return }

        if let pending = pendingOperation, let acc = accumulator, let value = Double(display) {
            let result = apply(pending, lhs: acc, rhs: value)
            display = format(result)
            lastOperand = value
            lastOperation = pending
            accumulator = nil
            pendingOperation = nil
            expressionHint = ""
            shouldResetDisplay = true
        } else if let lastOp = lastOperation, let last = lastOperand, let value = Double(display) {
            let result = apply(lastOp, lhs: value, rhs: last)
            display = format(result)
            shouldResetDisplay = true
        }
    }

    private func apply(_ op: Operation, lhs: Double, rhs: Double) -> Double {
        switch op {
        case .add: return lhs + rhs
        case .subtract: return lhs - rhs
        case .multiply: return lhs * rhs
        case .divide:
            guard rhs != 0 else {
                display = "Error"
                return 0
            }
            return lhs / rhs
        case .equals:
            return rhs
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
