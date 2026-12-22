import SwiftUI

@main
struct AudiobooksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = Store()

    var body: some Scene {
        WindowGroup {
            Group {
                if store.signedIn { LibraryView(store: store) } else { SignInView(store: store) }
            }
            .tint(.indigo)
        }
    }
}
