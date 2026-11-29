import SwiftUI

/// App shell: five tabs, the floating tab bar and the floating "+" button (Section 3).
/// Phase 2 only wires the design system; the screens are filled in Phase 3.
struct RootView: View {
    @State private var tab: AppTab = .home

    var body: some View {
        ZStack(alignment: .bottom) {
            BlushBackground()

            Group {
                switch tab {
                case .home: placeholder(.home, icon: "house.fill", message: "هون رح تشوفي قديش بتقدري تصرفي اليوم.")
                case .transactions: placeholder(.transactions, icon: "list.bullet.rectangle.fill", message: "لسا ما في حركات.")
                case .budget: placeholder(.budget, icon: "chart.pie.fill", message: "حطي حد لكل صنف وتابعي صرفك.")
                case .goals: placeholder(.goals, icon: "target", message: "حطي هدف وابدأي حوّشي له.")
                case .more: placeholder(.more, icon: "ellipsis.circle.fill", message: "الدوام والالتزامات والديون والإعدادات.")
                }
            }

            VStack(spacing: Theme.Space.m) {
                if tab == .home || tab == .transactions {
                    HStack {
                        AddButton(onTap: {}, menu: [
                            ("مصروف", "minus.circle", {}),
                            ("دخل", "plus.circle", {}),
                            ("تحويل", "arrow.left.arrow.right", {}),
                            ("مسح فاتورة", "doc.text.viewfinder", {}),
                            ("تقسيم فاتورة", "person.2", {}),
                            ("قبل ما أشتري", "cart", {})
                        ])
                        Spacer()
                    }
                    .padding(.horizontal, Theme.Space.screenMargin)
                }
                FloatingTabBar(selection: $tab)
            }
            .padding(.bottom, Theme.Space.s)
        }
    }

    private func placeholder(_ tab: AppTab, icon: String, message: String) -> some View {
        NavigationStack {
            ScrollView {
                EmptyStateView(systemImage: icon, message: message, buttonTitle: "قريباً") {}
                    .padding(.top, Theme.Space.xl)
                    .padding(.bottom, 140)
            }
            .scrollContentBackground(.hidden)
            .background { BlushBackground() }
            .navigationTitle(tab.title)
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

#Preview {
    RootView().environment(\.layoutDirection, .rightToLeft)
}
