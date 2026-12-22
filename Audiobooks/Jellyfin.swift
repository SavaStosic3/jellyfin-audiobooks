import Foundation

/// One audiobook: what the server says about it, plus what this iPhone keeps (download, position).
nonisolated struct Book: Codable, Identifiable, Hashable, Sendable {
    enum Download: String, Codable, Sendable { case none, queued, downloading, downloaded, failed }

    var id: String
    var title: String
    var author: String
    var durationSeconds: Double
    var sizeBytes: Int64
    var fileExtension: String
    var downloadState = Download.none
    var positionSeconds = 0.0
    var lastPlayedAt: Date?
    var queuedAt: Date?              // downloads go in tap order
    var downloadError: String?       // why the last download failed
    var finishedAt: Date?            // listened to the end; cleared when played again
    var genres: [String]?            // optional, as any new field must be: a library.json from before still loads
    var series: String?              // only when the library has two or more of its books
    var seriesNumber: Double?        // 2, or 2.5 for a story between books
    var speed: Double?               // chosen for this book; without one, the speed in Settings

    /// Tells apart two authors' series with the same name.
    var seriesId: String? { series.map { "\(author)\n\($0)" } }

    /// How far to go back when play starts again after a pause: nothing after a short one, more the longer it was,
    /// so you catch the thread.
    static func rewind(afterPause seconds: TimeInterval) -> Double {
        seconds >= 3600 ? 30 : seconds >= 900 ? 10 : seconds >= 60 ? 5 : 0
    }

    /// The books you're in the middle of, latest first: what Continue listening shows.
    static func recent(_ books: [Book]) -> [Book] {
        let started = books.filter { $0.downloadState == .downloaded && $0.positionSeconds > 0 && $0.finishedAt == nil && $0.lastPlayedAt != nil }
        return Array(started.sorted { $0.lastPlayedAt! > $1.lastPlayedAt! }.prefix(3))
    }

    /// What the widgets offer: the loaded book, then others you've started, latest first, then ones you haven't.
    static func toPickUp(_ books: [Book], loaded: String?) -> [Book] {
        func rank(_ b: Book) -> (Int, Date) {
            b.id == loaded ? (2, .distantPast) : b.positionSeconds > 0 ? (1, b.lastPlayedAt ?? .distantPast) : (0, b.queuedAt ?? .distantPast)
        }
        return Array(books.filter { $0.downloadState == .downloaded && $0.finishedAt == nil }.sorted { rank($0) > rank($1) }.prefix(4))
    }

    /// The server's new list, keeping what this iPhone knows about each book.
    /// A downloaded book the server no longer has stays, since it still plays.
    static func merge(server: [Book], local: [Book]) -> [Book] {
        let old = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let ids = Set(server.map(\.id))
        return server.map { s in
            guard var b = old[s.id] else { return s }
            (b.title, b.author, b.sizeBytes, b.genres) = (s.title, s.author, s.sizeBytes, s.genres)
            (b.series, b.seriesNumber) = (s.series, s.seriesNumber)
            if b.downloadState != .downloaded { (b.fileExtension, b.durationSeconds) = (s.fileExtension, s.durationSeconds) }
            // a downloaded file keeps its own type and length
            return b
        } + local.filter { !ids.contains($0.id) && $0.downloadState == .downloaded }
    }
}

/// An author and their books, in the order given.
nonisolated struct Author: Identifiable, Sendable {
    let name: String        // empty when the server gives none
    let books: [Book]
    var id: String { name }

    static func title(_ name: String) -> String { name.isEmpty ? "Unknown author" : name }

    /// By name; books with no author come last.
    static func group(_ books: [Book]) -> [Author] {
        Dictionary(grouping: books, by: \.author).map { Author(name: $0, books: $1) }
            .sorted { $0.name.isEmpty != $1.name.isEmpty ? $1.name.isEmpty : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A series and its books, first to last.
nonisolated struct Series: Identifiable, Sendable {
    let id: String
    let name: String
    let books: [Book]

    /// By name. Books in no series are left out.
    static func group(_ books: [Book]) -> [Series] {
        Dictionary(grouping: books.filter { $0.series != nil }, by: { $0.seriesId! })
            .map { Series(id: $0, name: $1[0].series!, books: inOrder($1)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// By number, then books without one by title.
    static func inOrder(_ books: [Book]) -> [Book] {
        books.sorted {
            let a = $0.seriesNumber ?? .infinity, b = $1.seriesNumber ?? .infinity
            return a != b ? a < b : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    typealias Found = (book: Book, path: String, album: String, track: Int?)

    /// Fills in each book's series. Jellyfin doesn't send one for audiobooks, so it's the folder inside the author's
    /// (Author/Series/Book), or else the album tag. Either counts only when two or more of the author's books share it:
    /// a folder or album with one book is that book's own.
    static func assign(_ found: [Found]) -> [Book] {
        let folders = found.map { folder($0.path, author: $0.book.author) }
        var inFolder: [[String]: Int] = [:], tracks: [[String]: [Int?]] = [:]
        for (f, folder) in zip(found, folders) {
            if let folder { inFolder[[f.book.author, folder.name], default: 0] += 1 }
            tracks[[f.book.author, f.album], default: []].append(f.track)
        }
        return zip(found, folders).map { f, folder in
            var b = f.book
            let album = tracks[[b.author, f.album]] ?? []
            if let folder, inFolder[[b.author, folder.name]]! > 1 {
                (b.series, b.seriesNumber) = (folder.name, number(folder.place))
            } else if !f.album.isEmpty, album.count > 1 {
                b.series = f.album
                if Set(album).count == album.count { b.seriesNumber = f.track.map(Double.init) }     // often 1 on every book
            }
            return b
        }
    }

    /// The folder just inside the author's, and what comes next in the path: the book's own folder or its file.
    private static func folder(_ path: String, author: String) -> (name: String, place: String)? {
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let parts = path.split { $0 == "/" || $0 == "\\" }.map(String.init)
        let author = words(author)
        guard let i = parts.dropLast().firstIndex(where: { !words($0).isEmpty && words($0).isSubset(of: author) }),    // "Lane, Ada" too
              i + 2 < parts.count else { return nil }
        return (parts[i + 1], parts[i + 2])
    }

    /// "02 - Title" → 2, "Book 2.5" → 2.5. A year or no number → nil.
    static func number(_ name: String) -> Double? {
        name.firstMatch(of: #/^(?:book|volume|vol\.?|part|#)?\s*(\d{1,3}(?:\.\d+)?)(?!\d)/#.ignoresCase()).flatMap { Double($0.1) }
    }
}

/// A chapter mark in a book's file.
nonisolated struct Chapter: Hashable, Sendable {
    let title: String
    let start: Double

    /// The chapter playing at `seconds`: the last one started by then.
    static func index(_ chapters: [Chapter], at seconds: Double) -> Int? {
        chapters.lastIndex { $0.start <= seconds + 0.5 }      // just after a jump to a chapter's start counts as in it
    }
}

/// Days left in the App Store version's 7-day trial, a part day counting as one. 0 once it's over.
nonisolated func trialDaysLeft(from start: Date, now: Date) -> Int {
    max(0, Int((start.addingTimeInterval(7 * 86400).timeIntervalSince(now) / 86400).rounded(.up)))
}

nonisolated func dayCount(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

nonisolated enum JellyfinError: LocalizedError, Equatable {
    case unreachable, needsHTTPS, notJellyfin, wrongPassword, signedOut, http(Int)

    var errorDescription: String? {
        switch self {
        case .unreachable: "Can't reach the server. Check the address, and that you're on its network."
        case .needsHTTPS: "iOS only allows http:// on your home network. Use the server's https:// address."
        case .notJellyfin: "That address isn't a Jellyfin server."
        case .wrongPassword: "Wrong username or password."
        case .signedOut: "The server signed you out. Sign in again."
        case .http(let code): "The server answered with error \(code)."
        }
    }
}

/// Talks to one Jellyfin server. Plain URLSession; every request carries the MediaBrowser header.
nonisolated struct Jellyfin: Sendable {
    var server: URL
    var device: String
    var deviceId: String
    var token: String?

    /// "192.168.1.10:8096/ " → http://192.168.1.10:8096. Nil when there's no host to call.
    static func normalise(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") && !s.hasSuffix("://") { s.removeLast() }
        guard let url = URL(string: s), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host(), !host.isEmpty else { return nil }
        return url
    }

    var authorization: String {
        let parts = [("Client", "Earstead"), ("Device", device), ("DeviceId", deviceId), ("Version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"), ("Token", token)]
        return "MediaBrowser " + parts.compactMap { k, v in v.map { "\(k)=\"\($0)\"" } }.joined(separator: ", ")
    }

    func request(_ path: String, _ query: [String: String] = [:]) -> URLRequest {
        var url = server.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var r = URLRequest(url: url, timeoutInterval: 10)
        r.setValue(authorization, forHTTPHeaderField: "Authorization")
        return r
    }

    @discardableResult
    func send(_ method: String, _ path: String, _ query: [String: String] = [:], body: [String: String]? = nil) async throws -> Data {
        var r = request(path, query)
        r.httpMethod = method
        if let body {
            r.httpBody = try JSONEncoder().encode(body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: r) }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }        // we stopped, not the server
        catch let e as URLError where e.code == .appTransportSecurityRequiresSecureConnection { throw JellyfinError.needsHTTPS }
        catch { throw JellyfinError.unreachable }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw token == nil ? JellyfinError.wrongPassword : JellyfinError.signedOut }
        guard (200..<300).contains(code) else { throw JellyfinError.http(code) }
        return data
    }

    /// The server's name and version, after checking it really is Jellyfin.
    func info() async throws -> (name: String, version: String) {
        struct Info: Decodable { let ServerName: String?; let Version: String?; let ProductName: String? }
        let data: Data
        // Anything but no answer at all (a 404, a router's login page) means this address isn't Jellyfin.
        do { data = try await send("GET", "System/Info/Public") } catch let e as JellyfinError where e != .unreachable && e != .needsHTTPS { throw JellyfinError.notJellyfin }
        guard let i = try? JSONDecoder().decode(Info.self, from: data), i.ProductName == "Jellyfin Server" else { throw JellyfinError.notJellyfin }
        return (i.ServerName ?? "Jellyfin", i.Version ?? "")
    }

    func signIn(user: String, password: String) async throws -> (token: String, userId: String, userName: String) {
        struct Auth: Decodable { let AccessToken: String; let User: User; struct User: Decodable { let Id: String; let Name: String } }
        let data = try await send("POST", "Users/AuthenticateByName", body: ["Username": user, "Pw": password])
        guard let a = try? JSONDecoder().decode(Auth.self, from: data) else { throw JellyfinError.notJellyfin }
        return (a.AccessToken, a.User.Id, a.User.Name)
    }

    /// Every audiobook in every Books library, by sort name.
    func books(userId: String) async throws -> [Book] {
        struct Page: Decodable { let Items: [Item] }
        struct Item: Decodable {
            let Id: String; let Name: String?; let AlbumArtist: String?; let Artists: [String]?
            let RunTimeTicks: Int64?; let Container: String?; let MediaSources: [Source]?; let Genres: [String]?
            let Album: String?; let IndexNumber: Int?
        }
        struct Source: Decodable { let Size: Int64?; let Path: String?; let Container: String? }
        let data = try await send("GET", "Users/\(userId)/Items", ["IncludeItemTypes": "AudioBook", "Recursive": "true",
                                                                    "SortBy": "SortName", "Fields": "MediaSources,Genres"])
        return Series.assign(try JSONDecoder().decode(Page.self, from: data).Items.compactMap { i in
            // The id and extension become a file name: letters, digits and dashes only.
            guard !i.Id.isEmpty, i.Id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
            let s = i.MediaSources?.first
            let fromPath = s?.Path.map { URL(filePath: $0).pathExtension } ?? ""
            // Container can be a list such as "mov,mp4,m4a"; the file's own extension is better when the server gives it.
            let ext = fromPath.isEmpty ? (s?.Container ?? i.Container ?? "m4b").split(separator: ",").first.map(String.init) ?? "m4b" : fromPath
            let book = Book(id: i.Id, title: i.Name ?? "Untitled",
                        author: [i.AlbumArtist, i.Artists?.first].compactMap { $0 }.first { !$0.isEmpty } ?? "",
                        durationSeconds: Double(i.RunTimeTicks ?? 0) / 10_000_000, sizeBytes: s?.Size ?? 0, fileExtension: ext.lowercased().filter { $0.isLetter || $0.isNumber }, genres: i.Genres)
            return (book, s?.Path ?? "", i.Album ?? "", i.IndexNumber)
        })
    }

    func cover(_ id: String, width: Int) -> URL {
        server.appending(path: "Items/\(id)/Images/Primary").appending(queryItems: [URLQueryItem(name: "maxWidth", value: "\(width)")])
    }
}
