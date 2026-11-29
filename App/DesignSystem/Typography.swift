import SwiftUI
import BudgetEngine

/// SF Pro Rounded everywhere. Built on text styles so Dynamic Type works.
enum Typo {
    static let largeTitle = Font.system(.largeTitle, design: .rounded).weight(.bold)      // 34pt
    static let title = Font.system(.title, design: .rounded).weight(.bold)                // 28pt
    static let title2 = Font.system(.title2, design: .rounded).weight(.semibold)
    static let headline = Font.system(.headline, design: .rounded)
    static let body = Font.system(.body, design: .rounded)
    static let callout = Font.system(.callout, design: .rounded)
    static let sectionLabel = Font.system(.footnote, design: .rounded).weight(.semibold)  // 13pt
    static let caption = Font.system(.caption, design: .rounded)

    /// Big money number (balance card). Bold, digits don't shift.
    static let bigNumber = Font.system(size: 44, weight: .bold, design: .rounded).monospacedDigit()
    static let number = Font.system(.title2, design: .rounded).weight(.bold).monospacedDigit()
    static let smallNumber = Font.system(.body, design: .rounded).weight(.semibold).monospacedDigit()
}

// MARK: - Eye button (hide amounts)

private struct HideAmountsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// When true, every `MoneyText` shows "•••" instead of the amount.
    var hideAmounts: Bool {
        get { self[HideAmountsKey.self] }
        set { self[HideAmountsKey.self] = newValue }
    }
}

/// An amount in JOD: rounded to 0.01 for display only, no trailing zeros, monospaced digits.
struct MoneyText: View {
    let amount: Decimal
    var font: Font = Typo.smallNumber
    var showsCurrency = true
    var signed = false
    @Environment(\.hideAmounts) private var hideAmounts

    var body: some View {
        Group {
            if hideAmounts {
                Text("•••")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: sign + MoneyFormat.plain(abs(amount)))
                    if showsCurrency {
                        Text("د.أ").font(Typo.caption).opacity(0.75)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .font(font)
        .accessibilityLabel(hideAmounts ? "المبلغ مخفي" : "\(MoneyFormat.plain(amount)) دينار")
    }

    private var sign: String {
        guard signed, amount != 0 else { return amount < 0 ? "−" : "" }
        return amount > 0 ? "+" : "−"
    }
}

/// 13pt section label in the secondary color.
struct SectionLabel: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(Typo.sectionLabel).foregroundStyle(Theme.textSecondary)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(Typo.sectionLabel)
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, Theme.Space.xs)
    }
}
