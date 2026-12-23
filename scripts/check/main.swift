// Checks Audiobooks/Jellyfin.swift against the stand-in server in scripts/mock_jellyfin.py. From Audiobooks/:
//   swiftc -o "$TMPDIR/audiobooks-check" Audiobooks/Jellyfin.swift Audiobooks/Glance.swift Audiobooks/Themes.swift scripts/check/main.swift && "$TMPDIR/audiobooks-check"
import Foundation

let mock = Process()
mock.executableURL = URL(filePath: "/usr/bin/python3")
mock.arguments = ["scripts/mock_jellyfin.py", "8097"]
mock.standardOutput = FileHandle.nullDevice
mock.standardError = FileHandle.nullDevice
try mock.run()
atexit { mock.terminate() }       // an assert stops the program before a defer would run

func fails(_ expected: JellyfinError, _ work: () async throws -> Void) async {
    do { try await work(); assertionFailure("expected \(expected)") } catch { assert(error as? JellyfinError == expected, "\(error)") }
}

// Addresses as typed.
assert(Jellyfin.normalise(" 192.168.1.10:8096/ ")?.absoluteString == "http://192.168.1.10:8096")
assert(Jellyfin.normalise("https://box.tail1234.ts.net")?.absoluteString == "https://box.tail1234.ts.net")
assert(Jellyfin.normalise("HTTP://media.local:8096")?.host() == "media.local")
assert(Jellyfin.normalise("") == nil && Jellyfin.normalise("ftp://x") == nil && Jellyfin.normalise("http://") == nil)

let server = Jellyfin.normalise("127.0.0.1:8097")!
var j = Jellyfin(server: server, device: "Check", deviceId: "check-device", token: nil)

var tries = 0
while (try? await j.info()) == nil && tries < 120 { tries += 1; try await Task.sleep(for: .seconds(0.5)) }   // it makes its audio first
let info = try await j.info()
assert(info.name == "Test Server" && info.version == "12.4.0")
await fails(.notJellyfin) { _ = try await Jellyfin(server: server.appending(path: "nothing-here"), device: "Check", deviceId: "d").info() }
await fails(.unreachable) { _ = try await Jellyfin(server: Jellyfin.normalise("127.0.0.1:9")!, device: "Check", deviceId: "d").info() }

await fails(.wrongPassword) { _ = try await j.signIn(user: "tester", password: "nope") }
let auth = try await j.signIn(user: "tester", password: "test-password-1")
assert(auth.userId == "u1" && auth.userName == "tester")

j.token = auth.token
let books = try await j.books(userId: auth.userId)
assert(books.map(\.title) == ["The Long Walk Home", "Rivers of Glass", "Untold Stories", "Winter Harbour"])
assert(books.map(\.author) == ["Ada Lane", "Ben Ortiz", "", "Ada Lane"])
assert(!books.contains { $0.id.contains("/") })          // the stand-in lists one with a path for an id
assert(books.map(\.fileExtension) == ["m4b", "mp3", "mov", "m4b"])
assert(books[0].durationSeconds == 12 * 3600 + 5 * 60 && books[0].sizeBytes == 312_000_000)
assert(j.cover("b1", width: 168).absoluteString == "http://127.0.0.1:8097/Items/b1/Images/Primary?maxWidth=168")

assert(books.map(\.genres) == [["Adventure", "Fiction"], ["Fiction"], nil, nil])

// Authors by name, unknown last.
let authors = Author.group([books[2], books[1], books[0], books[1]])
assert(authors.map(\.name) == ["Ada Lane", "Ben Ortiz", ""] && authors[1].books.count == 2)

// Series: from the folder inside the author's, else the album tag, and only when two books share it.
assert(books.map(\.series) == ["The Hill Road", nil, nil, "The Hill Road"] && books.map(\.seriesNumber) == [1, nil, nil, 2])
func series(_ list: (author: String, path: String, album: String, track: Int?)...) -> [Book] {
    Series.assign(list.enumerated().map { i, b in
        (Book(id: "\(i)", title: "T\(i)", author: b.author, durationSeconds: 1, sizeBytes: 1, fileExtension: "m4b"), b.path, b.album, b.track) })
}
let apart = series(("Ada Lane", "/b/Ada Lane/One/One.m4b", "One", 1), ("Ada Lane", "/b/Ada Lane/Two/Two.m4b", "Two", 1), ("", "/b/x.m4b", "", nil), ("", "/b/y.m4b", "", nil))
assert(apart.allSatisfy { $0.series == nil })
let windows = series(("Ada Lane", #"D:\Books\Lane, Ada\Hills\Book 10.m4b"#, "", nil), ("Ada Lane", #"D:\Books\Lane, Ada\Hills\Book 2.m4b"#, "", nil), ("Ada Lane", #"D:\Books\Lane, Ada\Hills\Extra.m4b"#, "", nil))
assert(Series.group(windows).map(\.name) == ["Hills"] && Series.group(windows)[0].books.map(\.id) == ["1", "0", "2"])
let tagged = series(("A", "/b/1.m4b", "Hills", 2), ("A", "/b/2.m4b", "Hills", 1), ("B", "/b/3.m4b", "Hills", 1))
assert(tagged.map(\.series) == ["Hills", "Hills", nil] && tagged.map(\.seriesNumber) == [2, 1, nil])
assert(series(("A", "", "Hills", 1), ("A", "", "Hills", 1)).allSatisfy { $0.series == "Hills" && $0.seriesNumber == nil })
assert(["02 - Two", "Book 2.5", "vol. 3 x", "#4", "1. One", "1984", "Two"].map(Series.number) == [2, 2.5, 3, 4, 1, nil, nil])

// Continue listening: started, downloaded and unfinished, latest first, three at most.
let started = (0..<7).map { i in
    var b = books[0]
    (b.id, b.downloadState, b.positionSeconds, b.lastPlayedAt) = ("\(i)", i == 6 ? .none : .downloaded, i == 5 ? 0 : 10, Date(timeIntervalSince1970: Double(i)))
    if i == 4 { b.finishedAt = .now }
    return b
}
assert(Book.recent(started).map(\.id) == ["3", "2", "1"])

// What the widgets offer: the loaded book, then started ones, then the rest; nothing finished or not downloaded.
assert(Book.toPickUp(started, loaded: "1").map(\.id) == ["1", "3", "2", "0"])
assert(Book.toPickUp(started, loaded: nil).map(\.id) == ["3", "2", "1", "0"] && Book.toPickUp([started[5], started[0]], loaded: "4").map(\.id) == ["0", "5"])

// Between messages from the app, a widget moves a playing book along, at its speed and no further than its end.
let then = Date(timeIntervalSince1970: 0)
var glance = Glance(books: [.init(id: "a", title: "", author: "", position: 100, duration: 1000)], playing: true, speed: 2, date: then)
assert(glance.at(then + 60).books[0].position == 220 && glance.at(then + 9999).books[0].position == 1000)
var next = glance.at(then + 60)
next.books[0].position -= 10
assert(glance.shows(next))                   // near enough
next.books[0].position -= 10
assert(!glance.shows(next))                  // skipped back
glance.playing = false
assert(glance.at(then + 60).books == glance.books && !glance.shows(next))

// A library.json from before genres were kept still loads.
let old = #"{"id":"x","title":"T","author":"A","durationSeconds":1,"sizeBytes":1,"fileExtension":"m4b","downloadState":"downloaded","positionSeconds":5}"#
assert(try! JSONDecoder().decode(Book.self, from: Data(old.utf8)).positionSeconds == 5)

// A refresh keeps what this iPhone knows; a downloaded book the server dropped stays.
var mine = books
mine[0].downloadState = .downloaded
mine[0].fileExtension = "m4a"
mine[0].positionSeconds = 600
mine[0].durationSeconds = 78
mine[0].finishedAt = .distantPast
mine[0].speed = 1.5
mine[0].series = nil
mine[1].downloadState = .queued
mine.append(Book(id: "gone", title: "Gone", author: "", durationSeconds: 1, sizeBytes: 1, fileExtension: "mp3", downloadState: .downloaded))
mine.append(Book(id: "gone2", title: "Gone too", author: "", durationSeconds: 1, sizeBytes: 1, fileExtension: "mp3"))
var fresh = books
fresh[0].title = "The Long Walk Home (Unabridged)"
let merged = Book.merge(server: fresh, local: mine)
assert(merged[0].genres == ["Adventure", "Fiction"] && merged[0].series == "The Hill Road" && merged[0].speed == 1.5)
assert(merged.map(\.id) == ["b1", "b2", "b3", "b4", "gone"])
assert(merged[0].title == "The Long Walk Home (Unabridged)" && merged[0].fileExtension == "m4a" && merged[0].positionSeconds == 600)
assert(merged[1].downloadState == .queued && merged[2].downloadState == .none)
assert(merged[0].durationSeconds == 78 && merged[0].finishedAt == .distantPast)       // the file's length, and finished, stay
assert(merged[1].durationSeconds == 45 * 60)

// Smart rewind, and which chapter is playing.
assert([0, 59, 60, 899, 900, 3600].map(Book.rewind(afterPause:)) == [0, 0, 5, 5, 10, 30])
let chapters = [Chapter(title: "A", start: 0), Chapter(title: "B", start: 20), Chapter(title: "C", start: 40)]
assert([0, 19, 19.6, 20, 45].map { Chapter.index(chapters, at: $0) } == [0, 0, 1, 1, 2])
assert(Chapter.index([], at: 5) == nil)

// Every theme's text is easy to read, in light and in dark, and a switch that's on shows its white knob.
for theme in Theme.allCases where theme != .standard {
    for p in [theme.palettes!.light, theme.palettes!.dark] {
        for (a, b) in [(p.ink, p.page), (p.ink, p.card), (p.sub, p.page), (p.sub, p.card), (p.accent, p.page), (p.accent, p.card), (p.onAccent, p.accent)] {
            assert(Palette.contrast(a, b) >= 4.5, "\(theme) \(String(a, radix: 16)) on \(String(b, radix: 16))")
        }
        assert(Palette.contrast(p.track, 0xFFFFFF) >= 2.5, "\(theme) switch")
    }
}

// The free trial: 7 days, a part day counting as one.
let began = Date(timeIntervalSince1970: 1_800_000_000)
assert([0, 1, 86400, 7 * 86400 - 1, 7 * 86400, 90 * 86400].map { trialDaysLeft(from: began, now: began.addingTimeInterval($0)) } == [7, 7, 6, 1, 0, 0])
assert(dayCount(1) == "1 day" && dayCount(7) == "7 days")

j.token = "revoked"
await fails(.signedOut) { _ = try await j.books(userId: auth.userId) }

print("All checks passed.")
