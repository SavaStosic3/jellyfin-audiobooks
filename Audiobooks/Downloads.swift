import AVFoundation
import SwiftUI

/// Downloads, in a background session that carries on with the app closed or the phone locked. Each tap makes
/// its task at once, while the app is open (iOS holds back tasks made in the background), and the session runs
/// them one at a time in that order. Files go to Books/{id}.{ext}, the cover to Books/{id}.jpg.
extension Store {
    /// iOS's callback for when it woke the app to finish downloads; called once the session has caught up.
    static var backgroundEventsDone: (() -> Void)?

    func book(_ id: String) -> Book? { library.books.first { $0.id == id } }

    func update(_ id: String, _ change: (inout Book) -> Void) {
        if let i = library.books.firstIndex(where: { $0.id == id }) { change(&library.books[i]) }
    }

    private func file(_ id: String, _ ext: String) -> URL { Self.folder.appending(path: "\(id).\(ext)") }

    /// The saved cover once a book is downloaded, else the server's.
    func cover(_ b: Book) -> URL? {
        let local = file(b.id, "jpg")
        if b.downloadState == .downloaded, FileManager.default.fileExists(atPath: local.path(percentEncoded: false)) { return local }
        return client()?.cover(b.id, width: 168)
    }

    func download(_ id: String) {
        update(id) { $0.downloadState = .queued; $0.queuedAt = .now; $0.downloadError = nil }
        var folder = Self.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        Task {      // the cover now, while the app is open
            guard let url = client()?.cover(id, width: 600), let (data, r) = try? await URLSession.shared.data(from: url),
                  (r as? HTTPURLResponse)?.statusCode == 200 else { return }
            try? data.write(to: file(id, "jpg"))
            player.updateWidgets()      // the book may have finished first
        }
        start(id)
    }

    /// Cancels a download, or deletes a downloaded book's file and cover. The listening position stays.
    func remove(_ id: String) {
        if player.bookId == id { player.close() }
        update(id) { $0.downloadState = .none; $0.queuedAt = nil; $0.downloadError = nil }
        progress[id] = nil
        cancelTasks(id)
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.lastPathComponent.hasPrefix(id + ".") { try? FileManager.default.removeItem(at: f) }
    }

    func removeAll() {
        for b in library.books where b.downloadState != .none { remove(b.id) }
        try? FileManager.default.removeItem(at: Self.folder)       // and anything left of books the server dropped
    }

    /// The size of everything in Books/.
    var storageUsed: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private var active: Set<Book.Download> { [.queued, .downloading] }

    /// Makes the book's task; it waits in the session until the one before it is done.
    private func start(_ id: String) {
        guard let c = client() else { return }
        let task: URLSessionDownloadTask
        let resume = file(id, "resume")
        if let data = try? Data(contentsOf: resume) {
            task = session.downloadTask(withResumeData: data)          // carries on from the bytes already here
            try? FileManager.default.removeItem(at: resume)            // tried once; a second failure starts over
        } else {
            var r = c.request("Items/\(id)/Download")
            r.timeoutInterval = 60
            r.allowsCellularAccess = !UserDefaults.standard.bool(forKey: "wifiOnly")   // without, iOS waits for Wi-Fi
            task = session.downloadTask(with: r)
        }
        task.taskDescription = id
        task.resume()
    }

    /// Books aren't in iPhone backups but library.json is, so after a restore the files are gone: offer them again.
    func forgetMissingFiles() {
        for b in library.books where b.downloadState == .downloaded
            && !FileManager.default.fileExists(atPath: file(b.id, b.fileExtension).path(percentEncoded: false)) {
            update(b.id) { $0.downloadState = .none }
        }
    }

    /// After the Wi-Fi setting changes. A task keeps the setting it was made with, so each is cancelled, in tap
    /// order, and didCompleteWithError makes it again.
    func restartDownloads() async {
        func queued(_ t: URLSessionTask) -> Date { t.taskDescription.flatMap(book)?.queuedAt ?? .distantPast }
        for t in await session.allTasks.sorted(by: { queued($0) < queued($1) }) { t.cancel() }
    }

    /// A file iOS can't play (some .ogg, protected books) becomes a failed download that says so.
    private func checkPlayable(_ id: String, _ url: URL) async {
        guard (try? await AVURLAsset(url: url).load(.isPlayable)) != true, book(id)?.downloadState == .downloaded else { return }
        remove(id)
        update(id) { $0.downloadState = .failed; $0.downloadError = "iPhone can't play this file (.\(url.pathExtension))." }
    }

    private func cancelTasks(_ id: String) {
        Task { for t in await session.allTasks where t.taskDescription == id { t.cancel() } }
    }

    /// After a relaunch: a waiting or downloading book with no task behind it (the app was swiped away) gets one again.
    func resumeDownloads() async {
        let running = Set(await session.allTasks.compactMap(\.taskDescription))
        let lost = library.books.filter { active.contains($0.downloadState) && !running.contains($0.id) }
        for b in lost.sorted(by: { ($0.queuedAt ?? .distantPast) < ($1.queuedAt ?? .distantPast) }) {
            update(b.id) { $0.downloadState = .queued }
            start(b.id)
        }
    }

    // The session's delegate queue is the main queue, so these run on the main actor.

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                                totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64) {
        MainActor.assumeIsolated {
            guard let id = downloadTask.taskDescription, let b = book(id), active.contains(b.downloadState) else { return }
            if b.downloadState == .queued { update(id) { $0.downloadState = .downloading } }     // its turn has come
            let total = expected > 0 ? expected : b.sizeBytes
            guard total > 0 else { return }
            let share = min(Double(written) / Double(total), 1)
            if share - (progress[id] ?? 0) >= 0.01 { progress[id] = share }     // redraw at each whole percent
        }
    }

    /// The file must be moved before this returns, or iOS deletes it.
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo temp: URL) {
        MainActor.assumeIsolated {
            guard let id = downloadTask.taskDescription, let b = book(id), active.contains(b.downloadState) else { return }
            progress[id] = nil
            let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                let reason = code == 401 || code == 403
                    ? "Jellyfin won't let this user download. Turn on Allow media downloading in Dashboard → Users."
                    : "The server answered with error \(code)."
                return update(id) { $0.downloadState = .failed; $0.downloadError = reason }
            }
            // The server's file name has the real extension, which AVPlayer goes by.
            let named = downloadTask.response?.suggestedFilename.map { URL(filePath: $0).pathExtension.lowercased() } ?? ""
            let ext = named.isEmpty ? b.fileExtension : named
            do {
                try? FileManager.default.removeItem(at: file(id, ext))
                try FileManager.default.moveItem(at: temp, to: file(id, ext))
                update(id) { $0.downloadState = .downloaded; $0.fileExtension = ext; $0.downloadError = nil }
                cancelTasks(id)          // a quick cancel and retry can leave a second one
                Task { await checkPlayable(id, file(id, ext)) }
            } catch {
                update(id) { $0.downloadState = .failed; $0.downloadError = "Couldn't save the file: \(error.localizedDescription)" }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        MainActor.assumeIsolated {
            // No error: didFinishDownloadingTo has dealt with it. Not waiting or downloading: it was cancelled here.
            guard let id = task.taskDescription, let error, let b = book(id), active.contains(b.downloadState) else { return }
            progress[id] = nil
            let e = error as NSError
            if let data = e.userInfo[NSURLSessionDownloadTaskResumeData] as? Data { try? data.write(to: file(id, "resume")) }
            if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled {
                update(id) { $0.downloadState = .queued }          // iOS stopped it, or the app was swiped away: go again
                start(id)
            } else {
                update(id) { $0.downloadState = .failed; $0.downloadError = e.localizedDescription }
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            Self.backgroundEventsDone?()
            Self.backgroundEventsDone = nil
        }
    }
}

/// Hands iOS's callback to the store when the app is woken for finished downloads.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Store.backgroundEventsDone = completionHandler
    }
}
