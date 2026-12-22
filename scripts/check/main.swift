// Checks Audiobooks/Jellyfin.swift against the stand-in server in scripts/mock_jellyfin.py. From Audiobooks/:
//   swiftc -o "$TMPDIR/audiobooks-check" Audiobooks/Jellyfin.swift scripts/check/main.swift && "$TMPDIR/audiobooks-check"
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
assert(books.map(\.title) == ["The Long Walk Home", "Rivers of Glass", "Untold Stories"])
assert(books.map(\.author) == ["Ada Lane", "Ben Ortiz", ""])
assert(!books.contains { $0.id.contains("/") })          // the stand-in lists one with a path for an id
assert(books.map(\.fileExtension) == ["m4b", "mp3", "mov"])
assert(books[0].durationSeconds == 12 * 3600 + 5 * 60 && books[0].sizeBytes == 312_000_000)
assert(j.cover("b1", width: 168).absoluteString == "http://127.0.0.1:8097/Items/b1/Images/Primary?maxWidth=168")

assert(books.map(\.genres) == [["Adventure", "Fiction"], ["Fiction"], nil])

// Authors by name, unknown last.
let authors = Author.group([books[2], books[1], books[0], books[1]])
assert(authors.map(\.name) == ["Ada Lane", "Ben Ortiz", ""] && authors[1].books.count == 2)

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
mine[1].downloadState = .queued
mine.append(Book(id: "gone", title: "Gone", author: "", durationSeconds: 1, sizeBytes: 1, fileExtension: "mp3", downloadState: .downloaded))
mine.append(Book(id: "gone2", title: "Gone too", author: "", durationSeconds: 1, sizeBytes: 1, fileExtension: "mp3"))
var fresh = books
fresh[0].title = "The Long Walk Home (Unabridged)"
let merged = Book.merge(server: fresh, local: mine)
assert(merged[0].genres == ["Adventure", "Fiction"])
assert(merged.map(\.id) == ["b1", "b2", "b3", "gone"])
assert(merged[0].title == "The Long Walk Home (Unabridged)" && merged[0].fileExtension == "m4a" && merged[0].positionSeconds == 600)
assert(merged[1].downloadState == .queued && merged[2].downloadState == .none)
assert(merged[0].durationSeconds == 78 && merged[0].finishedAt == .distantPast)       // the file's length, and finished, stay
assert(merged[1].durationSeconds == 45 * 60)

// Smart rewind, and which chapter is playing.
assert([0, 59, 60, 899, 900, 3600].map(Book.rewind(afterPause:)) == [0, 0, 5, 5, 10, 30])
let chapters = [Chapter(title: "A", start: 0), Chapter(title: "B", start: 20), Chapter(title: "C", start: 40)]
assert([0, 19, 19.6, 20, 45].map { Chapter.index(chapters, at: $0) } == [0, 0, 1, 1, 2])
assert(Chapter.index([], at: 5) == nil)

j.token = "revoked"
await fails(.signedOut) { _ = try await j.books(userId: auth.userId) }

print("All checks passed.")
