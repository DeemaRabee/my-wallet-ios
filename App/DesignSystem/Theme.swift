import SwiftUI
import UIKit

/// "Pink candy" theme (Section 6). Every color adapts to Light / Dark mode.
enum Theme {
    // MARK: Brand
    static let accent = Color(light: 0xE6176F, dark: 0xF0457F)
    static let gradientStart = Color(hex: 0xF0457F)
    static let gradientEnd = Color(hex: 0xE6176F)
    static let gradient = LinearGradient(colors: [gradientStart, gradientEnd],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)

    // MARK: Surfaces
    static let background = Color(light: 0xFBEFF4, dark: 0x17141C)
    static let card = Color(light: 0xFFFFFF, dark: 0x221E29)
    static let secondaryCard = Color(light: 0xEEF0F7, dark: 0x2C2734)
    static let darkButton = Color(light: 0x2A2A33, dark: 0x3A3442)
    static let softPink = Color(light: 0xFCE3EE, dark: 0x3A2232)

    // MARK: Text
    static let textPrimary = Color(light: 0x2A2A33, dark: 0xF4F0F6)
    static let textSecondary = Color(light: 0x8E8E9A, dark: 0xA39DAB)
    static let textOnPink = Color.white

    // MARK: Status
    static let good = Color(hex: 0x34C38F)
    static let warning = Color(hex: 0xFF9F43)
    static let bad = Color(hex: 0xFF4D6D)

    // MARK: Shape & spacing (8pt grid)
    enum Radius {
        static let card: CGFloat = 28
        static let small: CGFloat = 20
        static let tabBar: CGFloat = 32
    }
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        static let screenMargin: CGFloat = 20
    }
    static let buttonHeight: CGFloat = 54

    /// Very soft, pink-tinted shadow (6–10% opacity).
    static let shadowColor = Color(hex: 0xE6176F).opacity(0.08)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A color that switches between light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }
}

extension View {
    /// The soft pink card shadow used everywhere.
    func softShadow() -> some View {
        shadow(color: Theme.shadowColor, radius: 16, x: 0, y: 8)
    }
}
