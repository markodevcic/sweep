import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0B0C12)
    static let sidebar = Color(hex: 0x10121A)
    static let card = Color(hex: 0x141722)
    static let cardHi = Color(hex: 0x1A1E2D)
    static let field = Color(hex: 0x0F111A)
    static let border = Color(hex: 0x232738)
    static let line = Color(hex: 0x1A1E2A)
    static let text = Color(hex: 0xE8EAF2)
    static let muted = Color(hex: 0x8B90A5)
    static let dim = Color(hex: 0x6F7590)
    static let mint = Color(hex: 0x4FE3C1)
    static let violet = Color(hex: 0x8B7CFF)
    static let amber = Color(hex: 0xF5B44C)
    static let coral = Color(hex: 0xFF6B7A)
    static let blue = Color(hex: 0x5AB8FF)

    static let accent = LinearGradient(colors: [mint, violet], startPoint: .leading, endPoint: .trailing)
    static let accentDiag = LinearGradient(colors: [mint, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let warm = LinearGradient(colors: [violet, amber, coral], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Space Grotesk: numbers, sizes and headings.
    static func number(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        Fonts.font("Space Grotesk", size, weight, fallback: .rounded)
    }

    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { number(size, weight) }

    /// Inter: all other text.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Fonts.font("Inter", size, weight, fallback: .default)
    }

    static func mono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }

    static func riskColor(_ r: Risk) -> Color {
        switch r {
        case .safe: Color(hex: 0x7FF0D4)
        case .review: Color(hex: 0xFFD38A)
        case .caution: Color(hex: 0xFFB4BC)
        }
    }

    static func riskFill(_ r: Risk) -> Color {
        switch r {
        case .safe: mint.opacity(0.13)
        case .review: amber.opacity(0.13)
        case .caution: coral.opacity(0.14)
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}
