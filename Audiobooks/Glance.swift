import AppIntents
import Foundation

/// What the widgets show: the current book, then others to pick up. The app writes it, with small covers, to a folder
/// they share (the app group). The widgets see nothing else: no server, no token.
nonisolated struct Glance: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var author: String
        var position: Double
        var duration: Double
        var hasCover = false
    }

    var books: [Item] = []
    var playing = false         // the first book
    var speed = 1.0
    var accent = "indigo"       // an `Accent`, or a theme's as a hex color
    var date = Date.now         // when the positions were right

    /// The same later on: a playing book moves along without the app saying so.
    func at(_ later: Date) -> Glance {
        var g = self
        g.date = later
        if playing, let b = books.first {
            g.books[0].position = min(b.position + later.timeIntervalSince(date) * speed, max(b.duration, b.position))
        }
        return g
    }

    /// Whether widgets given this one already show `new`, give or take a few seconds. Then there's nothing to tell them.
    func shows(_ new: Glance) -> Bool {
        var g = at(new.date)
        if let a = g.books.first, let b = new.books.first, abs(a.position - b.position) < 15 { g.books[0].position = b.position }
        return g == new
    }

    /// The widgets' bundle id is the app's plus ".widgets".
    static let folder = Bundle.main.bundleIdentifier.flatMap {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group." + $0.replacing(#/\.widgets$/#, with: ""))
    }
    private static var file: URL? { folder?.appending(path: "glance.json") }
    static var covers: URL? { folder?.appending(path: "Covers") }
    static func cover(_ id: String) -> URL? { covers?.appending(path: "\(id).jpg") }

    static var saved: Glance {
        file.flatMap { try? JSONDecoder().decode(Glance.self, from: Data(contentsOf: $0)) } ?? Glance()
    }

    func save() {
        guard let file = Self.file else { return }
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}

/// A widget's play button. iOS runs it in the app, starting the app in the background if needed, so the app sets `run`.
struct PlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause a book"
    static let isDiscoverable = false       // for the widgets only, not the Shortcuts app
    @MainActor static var run: (@MainActor (_ id: String, _ play: Bool) async -> Void)?

    @Parameter(title: "Book") var id: String
    @Parameter(title: "Play") var play: Bool        // not "toggle": a widget can be behind, and must do what its button says

    init() {}
    init(id: String, play: Bool) { (self.id, self.play) = (id, play) }

    func perform() async throws -> some IntentResult {
        await Self.run?(id, play)
        return .result()
    }
}
