import SwiftUI

@main
struct AudiobooksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = Store()
    @State private var unlock = Unlock()
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("accent") private var accent = Accent.indigo
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if !unlock.open { LockedView(unlock: unlock) }
                else if store.signedIn { LibraryView(store: store).environment(unlock) }
                else { SignInView(store: store) }
            }
            .task { await unlock.watch() }
            .onChange(of: phase) { if phase == .active { Task { await unlock.refresh() } } }
            // Loads the last book at launch. Locked, nothing plays, from the lock screen either.
            .onChange(of: unlock.open, initial: true) { unlock.open ? store.player.openLast() : store.player.close() }
            .tint(accent.color)
            .preferredColorScheme(appearance.scheme)
        }
    }
}
