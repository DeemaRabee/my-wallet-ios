import SwiftUI

/// White rounded card floating on the blush background.
struct CardView<Content: View>: View {
    var padding: CGFloat = Theme.Space.m + 4
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .softShadow()
    }
}

/// Pink-gradient hero card, styled like a bank card (balance card, hero cards).
struct GradientCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .foregroundStyle(Theme.textOnPink)
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity)
            .background {
                ZStack(alignment: .topTrailing) {
                    Theme.gradient
                    // Two soft circles, like a payment card.
                    HStack(spacing: -14) {
                        Circle().fill(.white.opacity(0.22))
                        Circle().fill(.white.opacity(0.14))
                    }
                    .frame(width: 70, height: 40)
                    .padding(Theme.Space.m)
                    .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .shadow(color: Theme.gradientEnd.opacity(0.25), radius: 20, x: 0, y: 12)
    }
}

/// Category icon: white SF Symbol inside a rounded square with the pink gradient.
struct CategoryIcon: View {
    let systemName: String
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.gradient, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Progress bar: pink normally, orange near the limit, red when over.
struct StatusProgressBar: View {
    /// spent ÷ limit (can be above 1).
    let ratio: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.secondaryCard)
                Capsule().fill(color)
                    .frame(width: proxy.size.width * min(max(ratio, 0), 1))
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: ratio)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int((ratio * 100).rounded())) بالمية")
    }

    private var color: Color {
        if ratio > 1 { return Theme.bad }
        if ratio >= 0.75 { return Theme.warning }
        return Theme.accent
    }
}

/// Friendly empty state: an illustration, one sentence and one button.
struct EmptyStateView: View {
    let systemImage: String
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            ZStack {
                Circle().fill(Theme.softPink).frame(width: 120, height: 120)
                Image(systemName: systemImage)
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(Theme.gradient)
            }
            .accessibilityHidden(true)
            Text(message)
                .font(Typo.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            PillButton(title: buttonTitle, kind: .soft, action: action)
                .frame(maxWidth: 260)
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity)
    }
}

/// Large blurred pink circles behind the content.
struct BlushBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            Circle().fill(Theme.accent.opacity(0.18)).frame(width: 320).blur(radius: 90).offset(x: 150, y: -320)
            Circle().fill(Theme.gradientStart.opacity(0.14)).frame(width: 280).blur(radius: 90).offset(x: -160, y: 180)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
