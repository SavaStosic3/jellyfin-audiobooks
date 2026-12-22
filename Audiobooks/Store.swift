import SwiftUI
import Security

/// What library.json holds: the one server and user, this device's id, and the last book list.
nonisolated struct Library: Codable, Sendable {
    var server = ""
    var serverName = ""
    var serverVersion = ""
    var userId = ""
    var userName = ""
    var deviceId = UUID().uuidString
    var books: [Book] = []
}

/// The app's state. The token lives in Keychain; everything else in Application Support: library.json,
/// and the books in Books/. Downloads are in Downloads.swift.
@Observable
@MainActor final class Store: NSObject, URLSessionDownloadDelegate {     // the delegate methods are in Downloads.swift
    var library: Library { didSet { save(); player.updateWidgets() } }
    private(set) var token = Keychain.token
    private(set) var offline = false
    private(set) var refreshing = false
    var error: String?
    var progress: [String: Double] = [:]          // book id → share downloaded, while it downloads
    @ObservationIgnored lazy var player = Player(store: self)
    @ObservationIgnored lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "\(Bundle.main.bundleIdentifier ?? "audiobooks").downloads")
        c.httpMaximumConnectionsPerHost = 1          // one book at a time; the rest wait their turn
        return URLSession(configuration: c, delegate: self, delegateQueue: .main)
    }()

    static let file = URL.applicationSupportDirectory.appending(path: "library.json")
    static let folder = URL.applicationSupportDirectory.appending(path: "Books")

    override init() {
        library = (try? JSONDecoder().decode(Library.self, from: Data(contentsOf: Self.file))) ?? Library()
        super.init()
        UserDefaults.standard.register(defaults: ["wifiOnly": true, "skipBack": 15, "skipForward": 30, "speed": 1.0])
        forgetMissingFiles()
        Task { await resumeDownloads() }       // also reconnects to downloads that ran while the app was closed
    }

    var signedIn: Bool { token != nil && !library.userId.isEmpty }

    func client(_ server: URL? = nil) -> Jellyfin? {
        (server ?? URL(string: library.server)).map { Jellyfin(server: $0, device: UIDevice.current.name, deviceId: library.deviceId, token: token) }
    }

    /// Checks the server is Jellyfin, then signs in. Throws the error to show on the sign-in screen.
    func signIn(server: URL, user: String, password: String) async throws {
        let j = Jellyfin(server: server, device: UIDevice.current.name, deviceId: library.deviceId, token: nil)
        let info = try await j.info()
        let auth = try await j.signIn(user: user, password: password)
        Keychain.token = auth.token
        token = auth.token
        library.server = server.absoluteString
        (library.serverName, library.serverVersion) = info
        (library.userId, library.userName) = (auth.userId, auth.userName)
        offline = false
        error = nil
    }

    /// Ends the session on the server too, if it can be reached. Downloaded books stay.
    func signOut() async {
        _ = try? await client()?.send("POST", "Sessions/Logout")
        forget()
        error = nil
    }

    private func forget() {
        player.pause()
        for b in library.books where [.queued, .downloading].contains(b.downloadState) { remove(b.id) }    // they need the token
        Keychain.token = nil
        token = nil
        player.updateWidgets()
    }

    func refresh() async {
        guard let c = client(), !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            library.books = Book.merge(server: try await c.books(userId: library.userId), local: library.books)
            offline = false
            error = nil
        } catch is CancellationError {              // left the screen first: says nothing about the server
        } catch JellyfinError.unreachable {
            offline = true
        } catch JellyfinError.signedOut {
            guard signedIn else { return }          // signed out here meanwhile
            forget()
            error = JellyfinError.signedOut.localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(library).write(to: Self.file, options: .atomic)
        } catch {
            self.error = "Couldn't save the library: \(error.localizedDescription)"
        }
    }
}

/// The access token, readable after the first unlock so background downloads can use it.
enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "jellyfin", kSecAttrAccount as String: "token"]
    }

    static var token: String? {
        get {
            var q = query
            q[kSecReturnData as String] = true
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(decoding: d, as: UTF8.self)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var q = query
            q[kSecValueData as String] = Data(newValue.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
