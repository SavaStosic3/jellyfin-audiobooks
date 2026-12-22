import SwiftUI

@main
struct AudiobooksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = Store()
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("accent") private var accent = Accent.indigo

    var body: some Scene {
        WindowGroup {
            Group {
                if store.signedIn { LibraryView(store: store) } else { SignInView(store: store) }
            }
            .tint(accent.color)
            .preferredColorScheme(appearance.scheme)
        }
    }
}
