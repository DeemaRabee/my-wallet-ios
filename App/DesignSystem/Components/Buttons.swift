import SwiftUI
import UIKit

/// Cards and buttons scale to 0.97 when pressed, with a soft spring.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

enum PillKind {
    /// Magenta — the ONE primary action of a screen.
    case primary
    /// Charcoal — e.g. "+ إضافة التزام".
    case dark
    /// Light pink fill with magenta text.
    case soft
}

/// Full pill button, 54pt tall.
struct PillButton: View {
    let title: String
    var systemImage: String?
    var kind: PillKind = .primary
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: Theme.Space.s) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(Typo.headline)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
            .background(fill, in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    private var foreground: Color {
        switch kind {
        case .primary, .dark: return .white
        case .soft: return Theme.accent
        }
    }

    private var fill: AnyShapeStyle {
        switch kind {
        case .primary: return AnyShapeStyle(Theme.gradient)
        case .dark: return AnyShapeStyle(Theme.darkButton)
        case .soft: return AnyShapeStyle(Theme.softPink)
        }
    }
}

/// Haptic feedback when recording and paying.
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
