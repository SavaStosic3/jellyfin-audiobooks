import SwiftUI

@main
struct AudiobooksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: Store
    @State private var unlock: Unlock
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("accent") private var accent = Accent.indigo
    @Environment(\.scenePhase) private var phase

    init() {
        let store = Store(), unlock = Unlock()
        (_store, _unlock) = (State(initialValue: store), State(initialValue: unlock))
        PlayIntent.run = { id, play in          // maybe with no screen yet, so this checks the lock itself
            guard play else { return store.player.pause() }
            await unlock.refresh()
            store.player.locked = !unlock.open
            if unlock.open { store.player.open(id) }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if !unlock.open { LockedView(unlock: unlock) }
                else if store.signedIn { LibraryView(store: store).environment(unlock) }
                else { SignInView(store: store) }
            }
            .task { await unlock.watch() }
            .onChange(of: phase) { if phase == .active { Task { await unlock.refresh() } } }
            .onChange(of: unlock.open, initial: true) { store.player.locked = !unlock.open }
            .tint(accent.color)
            .preferredColorScheme(appearance.scheme)
        }
    }
}
