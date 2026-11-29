import SwiftUI

@main
struct MyWalletApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                // The whole UI is Arabic, right-to-left, whatever the phone language is.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_JO"))
                .tint(Theme.accent)
        }
    }
}
