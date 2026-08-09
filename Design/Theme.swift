import SwiftUI

enum CalcTheme {
    static let displayBackground = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let keypadBackground = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let digitKey = Color(red: 0.20, green: 0.20, blue: 0.22)
    static let digitKeyPressed = Color(red: 0.35, green: 0.35, blue: 0.38)
    static let functionKey = Color(red: 0.45, green: 0.45, blue: 0.48)
    static let operatorKey = Color(red: 1.0, green: 0.58, blue: 0.0)
    static let operatorKeyPressed = Color(red: 1.0, green: 0.72, blue: 0.35)
    static let displayText = Color.white
    static let secondaryText = Color.white.opacity(0.55)

    static let vaultBackground = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let vaultCard = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let vaultAccent = Color(red: 1.0, green: 0.58, blue: 0.0)
    static let vaultSecondary = Color(red: 0.55, green: 0.58, blue: 0.65)

    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let softSpring = Animation.spring(response: 0.45, dampingFraction: 0.86)
}

struct CalcKeyStyle: ButtonStyle {
    let fill: Color
    let pressedFill: Color
    let foreground: Color
    var fontSize: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .medium, design: .rounded))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Circle()
                    .fill(configuration.isPressed ? pressedFill : fill)
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
