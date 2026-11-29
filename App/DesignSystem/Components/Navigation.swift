import SwiftUI

/// Inner pill tabs: selected = light pink fill with magenta text, unselected = grey text.
struct PillTabs<Value: Hashable>: View {
    let items: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(items, id: \.value) { item in
                let isSelected = item.value == selection
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = item.value }
                } label: {
                    Text(item.title)
                        .font(Typo.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
                        .padding(.horizontal, Theme.Space.m)
                        .frame(minHeight: 44)
                        .background(isSelected ? Theme.softPink : .clear, in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

enum AppTab: Int, CaseIterable, Identifiable {
    case home, transactions, budget, goals, more
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "الرئيسية"
        case .transactions: return "الحركات"
        case .budget: return "الميزانية"
        case .goals: return "الأهداف"
        case .more: return "المزيد"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house"
        case .transactions: return "list.bullet.rectangle"
        case .budget: return "chart.pie"
        case .goals: return "target"
        case .more: return "ellipsis.circle"
        }
    }
}

/// Floating tab bar inside a white rounded container. Active = magenta, inactive = light grey.
struct FloatingTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    Haptics.tap()
                    selection = tab
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.systemImage)
                            .symbolVariant(isSelected ? .fill : .none)
                            .font(.system(size: 21, weight: .semibold))
                        Text(tab.title).font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.tabBar, style: .continuous))
        .background(Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.tabBar, style: .continuous))
        .softShadow()
        .padding(.horizontal, Theme.Space.m)
    }
}

/// Floating magenta "+" button. Tap = add an expense directly; long press = the full menu.
struct AddButton: View {
    let onTap: () -> Void
    let menu: [(title: String, systemImage: String, action: () -> Void)]

    var body: some View {
        Menu {
            ForEach(Array(menu.enumerated()), id: \.offset) { _, item in
                Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
                .background(Theme.gradient, in: Circle())
                .shadow(color: Theme.gradientEnd.opacity(0.35), radius: 14, x: 0, y: 8)
        } primaryAction: {
            Haptics.tap()
            onTap()
        }
        .accessibilityLabel("إضافة مصروف")
        .accessibilityHint("اضغطي مطولاً لخيارات أكثر")
    }
}
