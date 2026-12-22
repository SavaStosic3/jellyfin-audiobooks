import AVFoundation
import MediaPlayer
import UIKit
import WidgetKit

/// Plays downloaded books, with the screen locked too. The lock screen and Control Center show the book and
/// control it. The position is saved every 10 s of listening and on pause, so a book opens where you left it, and
/// the last book is loaded again when the app starts. Skip intervals, and the speed of books without their own, come
/// from Settings (UserDefaults) and apply as soon as they change. Chapters come from the file's own chapter marks.
@Observable
final class Player {
    static let speeds = [0.75, 1, 1.25, 1.5, 2]

    private(set) var bookId: String?
    private(set) var playing = false
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var chapters: [Chapter] = []       // empty when the file has fewer than two
    private(set) var sleepLeft: Double?             // seconds of listening left on a sleep timer
    private(set) var sleepAtChapterEnd = false
    @ObservationIgnored private var lastTick = Date.now
    @ObservationIgnored private unowned let store: Store
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var saved = 0.0           // the position last written to library.json
    @ObservationIgnored private var observers: [Any] = []
    @ObservationIgnored private var wantsPlay = false     // play was pressed last, not pause: a phone call may carry on after
    @ObservationIgnored private var seeks = 0             // numbers each jump, to know when the latest has landed
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var shown = Glance.saved  // what the widgets have

    /// While the free trial is over and the app not bought, nothing plays, from the lock screen or a widget either.
    var locked = false {
        didSet { locked ? close() : openLast() }
    }

    var book: Book? { bookId.flatMap(store.book) }
    var cover: URL? { book.flatMap(store.cover) }
    var chapterIndex: Int? { Chapter.index(chapters, at: position) }

    /// Where chapter `i` ends: the next one's start, or the end of the book.
    func chapterEnd(_ i: Int) -> Double { i + 1 < chapters.count ? chapters[i + 1].start : duration }

    /// Seconds until the sleep timer pauses, in real time (at 2× a chapter's end comes twice as soon).
    var sleepRemaining: Double? {
        if sleepAtChapterEnd, let i = chapterIndex { return (chapterEnd(i) - position) / speed }
        return sleepLeft
    }
    /// The book's own speed, or the one in Settings.
    var speed: Double { book?.speed ?? UserDefaults.standard.double(forKey: "speed") }

    func setSpeed(_ speed: Double) {
        guard let id = bookId else { return }
        store.update(id) { $0.speed = speed }
        settingsChanged()
    }

    init(store: Store) {
        self.store = store
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.ticked(t.seconds) }
        }
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ object: Any? = nil, _ act: @escaping @MainActor (Player, Notification) -> Void) {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                nonisolated(unsafe) let note = note           // delivered on the main queue, used there only
                MainActor.assumeIsolated { if let self { act(self, note) } }
            })
        }
        on(AVPlayer.rateDidChangeNotification, player) { p, _ in p.rateChanged() }
        on(AVPlayerItem.didPlayToEndTimeNotification) { p, _ in p.finished() }
        on(UserDefaults.didChangeNotification) { p, _ in p.settingsChanged() }
        on(AVAudioSession.interruptionNotification) { p, note in      // a phone call: iOS pauses; carry on after if it says so
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue,
               AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume), p.wantsPlay { p.play() }
        }
        on(AVAudioSession.routeChangeNotification) { p, note in       // headphones unplugged
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { p.pause() }
        }
        on(UIApplication.willTerminateNotification) { p, _ in p.pause() }       // keeps the place, and the widgets right
        remoteCommands()
        settingsChanged()
    }

    /// Pick up where you left off: the last book you played is ready in the mini player.
    func openLast() {
        guard bookId == nil else { return }         // a widget may have started one already
        let played = store.library.books.filter { $0.downloadState == .downloaded && $0.lastPlayedAt != nil }
        if let last = played.max(by: { $0.lastPlayedAt! < $1.lastPlayedAt! }) { open(last.id, play: false) }
    }

    /// Loads a downloaded book where you left it and plays it. The same book again just carries on.
    func open(_ id: String, play start: Bool = true) {
        guard let b = store.book(id), b.downloadState == .downloaded else { return }
        if id != bookId {
            save()
            if sleepAtChapterEnd { sleep(minutes: nil) }        // that chapter was in the other book
            let url = Store.folder.appending(path: "\(id).\(b.fileExtension)")
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            bookId = id
            (position, saved, duration, chapters) = (b.positionSeconds, b.positionSeconds, b.durationSeconds, [])
            jump(b.positionSeconds)
            settingsChanged()                       // this book may have its own speed
            Task { await read(url, id) }
        }
        if start { play() }
    }

    /// The file's own length, which beats the server's, and its chapter marks.
    private func read(_ url: URL, _ id: String) async {
        let asset = AVURLAsset(url: url)
        let d = (try? await asset.load(.duration).seconds) ?? 0
        // Chapter names often carry no language ("und"), so ask for the file's own languages too.
        let locales = (try? await asset.load(.availableChapterLocales)) ?? []
        let groups = (try? await asset.loadChapterMetadataGroups(
            bestMatchingPreferredLanguages: Locale.preferredLanguages + locales.map(\.identifier))) ?? []
        var found: [Chapter] = []
        for g in groups {
            let title = try? await AVMetadataItem.metadataItems(from: g.items, filteredByIdentifier: .commonIdentifierTitle)
                .first?.load(.stringValue)
            found.append(Chapter(title: title ?? "Chapter \(found.count + 1)", start: g.timeRange.start.seconds))
        }
        guard bookId == id else { return }
        chapters = found.count > 1 ? found : []
        if d > 0 {
            duration = d
            store.update(id) { $0.durationSeconds = d }     // so the library's "left" matches the file
        }
        nowPlaying()
    }

    /// Stops and forgets the book, as when its file is deleted.
    func close() {
        save()
        player.pause()      // or the next book opened starts playing by itself
        player.replaceCurrentItem(with: nil)
        bookId = nil
        playing = false
        wantsPlay = false
        chapters = []
        sleep(minutes: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateWidgets()
    }

    /// Plays: a finished book from the start, any other going back a little if the last listen was a while ago
    /// (smart rewind).
    func play() {
        guard let b = book, !playing else { return }
        if b.finishedAt != nil { seek(0) } else if let last = b.lastPlayedAt {
            let back = Book.rewind(afterPause: Date.now.timeIntervalSince(last))
            if back > 0 { seek(position - back) }
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        lastTick = .now
        wantsPlay = true
        player.play()
        rateChanged()       // now, not at the notification: a widget redraws as soon as its button is done
    }

    /// A sleep timer of `minutes` of listening, or none.
    func sleep(minutes: Int?) {
        sleepLeft = minutes.map { Double($0) * 60 }
        sleepAtChapterEnd = false
        player.volume = 1
    }

    func sleepAtEndOfChapter() {
        sleep(minutes: nil)
        sleepAtChapterEnd = true
    }

    func pause() {
        wantsPlay = false
        player.pause()
        rateChanged()
    }

    /// Marks a book finished by hand, or not. Its place is kept, so a mistake costs nothing.
    func setFinished(_ id: String, _ done: Bool) {
        if done && id == bookId { pause() }
        store.update(id) { $0.finishedAt = done ? .now : nil }
    }

    func startOver(_ id: String) {
        if id == bookId { seek(0) }
        store.update(id) { $0.positionSeconds = 0; $0.finishedAt = nil }
    }

    func toggle() { playing ? pause() : play() }
    func skip(_ seconds: Double) { seek(position + seconds) }

    func seek(_ seconds: Double) {
        position = max(duration > 0 ? min(seconds, duration) : seconds, 0)      // the length may not be known yet
        if let b = book, b.finishedAt != nil { store.update(b.id) { $0.finishedAt = nil } }      // listening again
        jump(position)
        save()
        nowPlaying()
    }

    /// Moves the audio. Until it lands, the player still reports the old place (or the old book's), so `ticked` waits:
    /// otherwise that place would be shown, and saved over the right one.
    private func jump(_ seconds: Double) {
        seeks += 1
        seeking = true
        let this = seeks
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { @Sendable [weak self] _ in
            Task { @MainActor in if let self, self.seeks == this { self.seeking = false } }
        }
    }

    private func ticked(_ seconds: Double) {
        guard bookId != nil, !seeking, seconds.isFinite else { return }
        position = seconds
        if abs(position - saved) >= 10 { save() }
        let now = Date.now
        if playing, let left = sleepLeft { sleepLeft = left - min(now.timeIntervalSince(lastTick), 1) }   // counts listening only
        lastTick = now
        if playing, let r = sleepRemaining {
            player.volume = Float(min(max(r / 10, 0), 1))       // fades out over the last 10 s
            // Ticks come every 0.5 s of book, so stop a little early rather than step past a chapter's end.
            // The last chapter plays right out, so the book counts as finished.
            let lastChapter = sleepAtChapterEnd && chapterIndex == chapters.count - 1
            if r <= 0.7 && !lastChapter { pause(); sleep(minutes: nil) }
        }
    }

    private func rateChanged() {
        let now = player.rate != 0
        if playing && !now { save() }
        playing = now
        nowPlaying()
    }

    /// At the end, the book is marked finished and goes back to the start for next time.
    private func finished() {
        guard let id = bookId else { return }
        wantsPlay = false
        position = 0
        jump(0)
        save()
        store.update(id) { $0.finishedAt = .now }
        sleep(minutes: nil)
    }

    private func save() {
        guard let id = bookId else { return }
        saved = position
        store.update(id) { $0.positionSeconds = self.position; $0.lastPlayedAt = .now }
    }

    private func settingsChanged() {
        player.defaultRate = Float(speed)
        if playing { player.rate = Float(speed) }
        let c = MPRemoteCommandCenter.shared()
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: UserDefaults.standard.integer(forKey: "skipBack"))]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: UserDefaults.standard.integer(forKey: "skipForward"))]
        updateWidgets()
    }

    /// Tells the widgets what's playing and what to pick up, unless they show it already. Cheap, so called on any change.
    func updateWidgets() {
        guard let covers = Glance.covers else { return }
        let books = locked || !store.signedIn ? [] : Book.toPickUp(store.library.books, loaded: bookId)
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        let new = Glance(books: books.map { b in
            let loaded = b.id == bookId
            return Glance.Item(id: b.id, title: b.title, author: b.author, position: loaded ? position : b.positionSeconds,
                               duration: loaded ? duration : b.durationSeconds, hasCover: smallCover(b))
        }, playing: playing && books.first?.id == bookId, speed: speed, accent: UserDefaults.standard.string(forKey: "accent") ?? "indigo")
        guard !shown.shows(new) else { return }
        shown = new
        new.save()
        for file in (try? FileManager.default.contentsOfDirectory(at: covers, includingPropertiesForKeys: nil)) ?? []
        where !books.contains(where: { $0.id == file.deletingPathExtension().lastPathComponent }) {
            try? FileManager.default.removeItem(at: file)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Makes the widgets' copy of a cover, once: a square of 400 pixels, as widgets get little memory.
    private func smallCover(_ b: Book) -> Bool {
        guard let small = Glance.cover(b.id) else { return false }
        if FileManager.default.fileExists(atPath: small.path(percentEncoded: false)) { return true }
        guard let url = store.cover(b), url.isFileURL, let image = UIImage(contentsOfFile: url.path(percentEncoded: false)),
              min(image.size.width, image.size.height) > 0 else { return false }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = 400 / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let data = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: CGPoint(x: (400 - size.width) / 2, y: (400 - size.height) / 2), size: size))
        }
        return (try? data.write(to: small)) != nil
    }

    /// The lock screen's and Control Center's buttons. Their handlers may run off the main thread.
    private func remoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        func handle(_ command: MPRemoteCommand, _ act: @escaping @MainActor (Player, MPRemoteCommandEvent) -> Void) {
            command.addTarget { @Sendable [weak self] event in
                nonisolated(unsafe) let event = event
                Task { @MainActor in if let self { act(self, event) } }
                return .success
            }
        }
        handle(c.playCommand) { p, _ in p.play() }
        handle(c.pauseCommand) { p, _ in p.pause() }
        handle(c.togglePlayPauseCommand) { p, _ in p.toggle() }
        handle(c.skipBackwardCommand) { p, e in p.skip(-((e as? MPSkipIntervalCommandEvent)?.interval ?? 15)) }
        handle(c.skipForwardCommand) { p, e in p.skip((e as? MPSkipIntervalCommandEvent)?.interval ?? 30) }
        handle(c.changePlaybackPositionCommand) { p, e in p.seek((e as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? p.position) }
    }

    private func nowPlaying() {
        updateWidgets()
        guard let b = book else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: b.title, MPMediaItemPropertyArtist: b.author,
            MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0, MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
        ]
        if let path = cover?.path(percentEncoded: false), cover?.isFileURL == true, let image = UIImage(contentsOfFile: path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

/// "1:02:03", or "4:05" under an hour.
func clock(_ seconds: Double) -> String {
    let s = Duration.seconds(max(seconds, 0).rounded(.down))
    return s.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
}
