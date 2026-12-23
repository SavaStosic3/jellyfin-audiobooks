import SwiftUI

/// The full player: cover, title, author and chapter, a scrubber with time gone and left, back, play and forward,
/// and under them speed, sleep timer and chapters.
struct PlayerView: View {
    let player: Player
    @Environment(\.dismiss) private var dismiss
    @AppStorage("skipBack") private var back = 15
    @AppStorage("skipForward") private var forward = 30
    @State private var scrub: Double?          // where the scrubber is while it's dragged
    @State private var showChapters = false

    var body: some View {
        if let b = player.book {
            let t = scrub ?? player.position, look = Look.shared
            VStack(spacing: 22) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close player")
                    Spacer()
                }
                .padding(.horizontal, -10)
                Cover(url: player.cover, size: nil)
                    .frame(maxWidth: 340)
                    .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
                    .layoutPriority(-1)                    // shrinks first when big text needs the room
                VStack(spacing: 4) {
                    Text(b.title).font(look.title(.title2, 22)).multilineTextAlignment(.center).lineLimit(2)
                    if !b.author.isEmpty { Text(b.author).quiet().foregroundStyle(.secondary).lineLimit(1) }
                    if let i = player.chapterIndex, !player.chapters.isEmpty {
                        Text(player.chapters[i].title).font(.subheadline.weight(.medium)).foregroundStyle(look.highlight).lineLimit(1)
                            .accessibilityLabel("Chapter \(i + 1) of \(player.chapters.count), \(player.chapters[i].title)")
                    }
                }
                .inked()
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { t }, set: { scrub = $0 }), in: 0...max(player.duration, 1)) { editing in
                        if !editing, let s = scrub { player.seek(s); scrub = nil }
                    }
                    .tint(look.highlight)
                    .accessibilityLabel("Position").accessibilityValue("\(clock(t)) of \(clock(player.duration))")
                    HStack {
                        Text(clock(t))
                        Spacer()
                        Text("-" + clock(player.duration - t))
                    }
                    .font(.caption).monospacedDigit().quiet().foregroundStyle(.secondary)
                }
                HStack(spacing: 48) {
                    Button { player.skip(-Double(back)) } label: { Image(systemName: "gobackward.\(back)").font(.system(size: 34)) }
                        .accessibilityLabel("Back \(back) seconds")
                    Button { player.toggle() } label: {
                        Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 78))
                    }
                    .tint(look.highlight)
                    .accessibilityLabel(player.playing ? "Pause" : "Play")
                    Button { player.skip(Double(forward)) } label: { Image(systemName: "goforward.\(forward)").font(.system(size: 34)) }
                        .accessibilityLabel("Forward \(forward) seconds")
                }
                HStack {
                    Menu {
                        Picker("Speed", selection: Binding(get: { player.speed }, set: { player.setSpeed($0) })) {
                            ForEach(Player.speeds, id: \.self) { Text("\($0.formatted())×") }
                        }
                    } label: {
                        Text("\(player.speed.formatted())×").font(.body.weight(.semibold)).monospacedDigit().frame(minWidth: 60, minHeight: 44)
                    }
                    .accessibilityLabel("Playback speed").accessibilityValue("\(player.speed.formatted()) times")
                    Spacer()
                    sleepMenu
                    Spacer()
                    Button { showChapters = true } label: {
                        Image(systemName: "list.bullet").font(.title3).frame(minWidth: 60, minHeight: 44)
                    }
                    .accessibilityLabel("Chapters")
                    .disabled(player.chapters.isEmpty)
                    .opacity(player.chapters.isEmpty ? 0 : 1)
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 8)
            .tint(look.ink ?? look.highlight)            // a theme highlights only the play button and the place
            .presentationDragIndicator(.visible).themedSheet()
            .sheet(isPresented: $showChapters) { ChaptersView(player: player).tint(look.highlight) }
        }
    }

    private var sleepMenu: some View {
        Menu {
            if player.sleepRemaining != nil { Button("Turn off", systemImage: "moon.slash") { player.sleep(minutes: nil) } }
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { m in Button("\(m) minutes") { player.sleep(minutes: m) } }
            if !player.chapters.isEmpty { Button("End of chapter") { player.sleepAtEndOfChapter() } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: player.sleepRemaining == nil ? "moon.zzz" : "moon.zzz.fill").font(.title3)
                if player.sleepAtChapterEnd { Text("End of chapter") }
                else if let r = player.sleepRemaining { Text(clock(r)).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(player.sleepAtChapterEnd ? "End of chapter" : player.sleepRemaining.map { "\(clock($0)) left" } ?? "Off")
    }
}

/// The book's chapters: tap one to go to its start.
struct ChaptersView: View {
    let player: Player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = player.chapterIndex
        NavigationStack {
            ScrollViewReader { list in
                List(Array(player.chapters.enumerated()), id: \.offset) { i, c in
                    Button { player.seek(c.start); dismiss() } label: {
                        HStack {
                            Image(systemName: "speaker.wave.2.fill").font(.caption).foregroundStyle(.tint)
                                .opacity(i == current ? 1 : 0).accessibilityHidden(true)
                            Text(c.title).fontWeight(i == current ? .semibold : .regular).foregroundStyle(Look.shared.ink ?? .primary)
                            Spacer()
                            Text(clock(player.chapterEnd(i) - c.start)).monospacedDigit().foregroundStyle(Look.shared.sub ?? .secondary)
                        }
                    }
                    .accessibilityAddTraits(i == current ? .isSelected : [])
                    .themedRows()
                }
                .themedPage()
                .task {      // long books: start at the chapter you're in, once the sheet has settled at its half height
                    try? await Task.sleep(for: .milliseconds(50))
                    if let current { list.scrollTo(current, anchor: .center) }
                }
            }
            .navigationTitle("Chapters").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large]).themedSheet()
    }
}

extension View {
    /// Goes on every page, not once around them all: that covers the search field, at the bottom since iOS 26, and a
    /// page's last row.
    func miniPlayer(_ player: Player, open: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom) { MiniPlayer(player: player, open: open) }
    }
}

/// The book that's loaded, at the bottom of the screen: tap for the full player.
struct MiniPlayer: View {
    let player: Player
    let open: () -> Void

    var body: some View {
        if let b = player.book {
            let look = Look.shared
            HStack(spacing: 12) {
                Cover(url: player.cover, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.title).font(look.title(.subheadline, 15)).lineLimit(1)
                    Text(player.chapterIndex.map { player.chapters[$0].title } ?? clock(player.position) + " of " + clock(player.duration))
                        .font(.caption).monospacedDigit().quiet().foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens the player").inked()
                Spacer(minLength: 0)
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
            }
            .padding(.leading, 10).padding(.trailing, 6).padding(.top, 8).padding(.bottom, 11)
            .overlay(alignment: .bottom) {
                Bar(progress: player.duration > 0 ? player.position / player.duration : 0).padding(.horizontal, 16).padding(.bottom, 4)
            }
            .background(look.card.map(AnyShapeStyle.init) ?? AnyShapeStyle(.regularMaterial), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(look.line ?? .clear) }
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .padding(.horizontal, 12).padding(.bottom, 4)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)      // a bar, not a page: stays small enough to see past
        }
    }
}
