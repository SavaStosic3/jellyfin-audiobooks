import SwiftUI
import WidgetKit

/// One widget, "Continue listening", in three sizes for the Home Screen and three for the Lock Screen. The app sends it
/// a new `Glance` whenever something changes, so all it does by itself is move a playing book along.
@main
struct ContinueListening: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ContinueListening", provider: Provider()) { GlanceView(glance: $0) }
            .configurationDisplayName("Continue listening")
            .description("Pick up your book where you left off.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

nonisolated extension Glance: TimelineEntry {
    /// For the widget gallery, before there are any books.
    static let sample = Glance(books: [
        Item(id: "1", title: "The Long Walk Home", author: "Ada Lane", position: 15_000, duration: 43_500),
        Item(id: "2", title: "Rivers of Glass", author: "Ben Ortiz", position: 9_000, duration: 25_000),
        Item(id: "3", title: "Winter Harbour", author: "Ada Lane", position: 0, duration: 28_800),
    ])
}

nonisolated struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Glance { .sample }

    func getSnapshot(in context: Context, completion: @escaping (Glance) -> Void) {
        let g = Glance.saved.at(.now)
        completion(context.isPreview && g.books.isEmpty ? .sample : g)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Glance>) -> Void) {
        let g = Glance.saved, now = Date.now
        let entries = g.playing ? (0..<30).map { g.at(now + Double($0) * 120) } : [g.at(now)]     // every 2 minutes for an hour
        completion(Timeline(entries: entries, policy: g.playing ? .atEnd : .never))
    }
}

struct GlanceView: View {
    let glance: Glance
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let b = glance.books.first { content(b) } else { empty }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Wash(id: glance.books.first?.id, accent: glance.accent) }
        .widgetURL(glance.books.first?.link)
    }

    @ViewBuilder private func content(_ b: Glance.Item) -> some View {
        switch family {
        case .accessoryInline:
            ViewThatFits {      // the title alone, where the time would be cut off
                if let left = b.left { Label("\(b.title) · \(left)", systemImage: "headphones") }
                Label(b.title, systemImage: "headphones")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()     // behind the button: inside it, iOS misses the taps
                Button(intent: PlayIntent(id: b.id, play: !glance.playing)) {
                    ZStack {
                        Ring(progress: b.progress, width: 5).padding(3)
                        Image(systemName: glance.playing ? "pause.fill" : "play.fill").font(.title2)
                    }
                    .contentShape(.circle)      // all of it, not just the ring and the symbol
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(glance.playing ? "Pause" : "Play") \(b.title)").accessibilityValue(b.left ?? "")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(b.title).font(.headline).lineLimit(1).widgetAccentable()
                if let left = b.left { Text(left).font(.subheadline).lineLimit(1) }
                Bar(progress: b.progress, color: AnyShapeStyle(.primary)).padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium: wide(b)
        case .systemLarge where glance.books.count > 2:
            VStack(spacing: 0) {
                wide(b).frame(height: 130)
                ForEach(glance.books.dropFirst()) { Spacer(minLength: 8); row($0) }
            }
        case .systemLarge:      // room for a big cover
            VStack(alignment: .leading, spacing: 12) {
                SmallCover(book: b).frame(maxWidth: .infinity)
                HStack { titles(b); PlayButton(book: b, playing: glance.playing, size: 44) }
                left(b)
                ForEach(glance.books.dropFirst()) { row($0).padding(.top, 4) }
            }
        default:
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    SmallCover(book: b).frame(maxWidth: .infinity, maxHeight: 60, alignment: .topLeading)
                    PlayButton(book: b, playing: glance.playing, size: 40)
                }
                Spacer(minLength: 6)
                Text(b.title).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                left(b).padding(.top, 3)
            }
        }
    }

    /// The cover at the left, everything else beside it.
    private func wide(_ b: Glance.Item) -> some View {
        HStack(spacing: 14) {
            SmallCover(book: b)
            VStack(alignment: .leading, spacing: 0) {
                titles(b)
                Spacer(minLength: 4)
                HStack(alignment: .bottom, spacing: 12) {
                    left(b)
                    PlayButton(book: b, playing: glance.playing, size: 44)
                }
            }
        }
    }

    private func row(_ b: Glance.Item) -> some View {
        HStack(spacing: 12) {
            Link(destination: b.link) {
                HStack(spacing: 12) {
                    SmallCover(book: b).frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let left = b.left { Text(left).font(.caption).opacity(0.85).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            PlayButton(book: b, playing: false, size: 32)
        }
    }

    private func titles(_ b: Glance.Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(b.title).font(.headline).lineLimit(2).minimumScaleFactor(0.85)
            if !b.author.isEmpty { Text(b.author).font(.subheadline).opacity(0.85).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func left(_ b: Glance.Item) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let left = b.left { Text(left).font(.caption).opacity(0.85).lineLimit(1).minimumScaleFactor(0.8) }
            Bar(progress: b.progress, color: AnyShapeStyle(.white))
        }
    }

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryInline: Label("Choose a book", systemImage: "headphones")
        case .accessoryCircular: ZStack { AccessoryWidgetBackground(); Image(systemName: "headphones").font(.title2) }
        case .accessoryRectangular: Label("Choose a book in Earstead", systemImage: "headphones").font(.headline)
        default:
            VStack(spacing: 10) {
                Image(systemName: "headphones").font(.system(size: 34, weight: .semibold))
                Text("Choose a book in Earstead").font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PlayButton: View {
    let book: Glance.Item
    let playing: Bool
    let size: CGFloat

    var body: some View {
        Button(intent: PlayIntent(id: book.id, play: !playing)) {
            Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: size))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(playing ? "Pause" : "Play") \(book.title)")
    }
}

/// The app's small copy of a cover, or headphones when the book has none.
struct SmallCover: View {
    let book: Glance.Item

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = Glance.cover(book.id).flatMap({ UIImage(contentsOfFile: $0.path(percentEncoded: false)) }) {
                    picture(image)
                } else {
                    GeometryReader { g in
                        Image(systemName: "headphones").font(.system(size: g.size.width * 0.4, weight: .semibold))
                            .frame(width: g.size.width, height: g.size.height).background(.white.opacity(0.2))
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    /// In colour even when the Home Screen is tinted or clear.
    @ViewBuilder private func picture(_ image: UIImage) -> some View {
        if #available(iOS 18, *) { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
        else { Image(uiImage: image).resizable().scaledToFill() }
    }
}

/// The widget's background: the cover's own colours, run together and dark enough for white text on any cover.
struct Wash: View {
    let id: String?
    let accent: String

    var body: some View {
        if let id, let tiny = Glance.cover(id).flatMap({ UIImage(contentsOfFile: $0.path(percentEncoded: false)) })?
            .preparingThumbnail(of: CGSize(width: 4, height: 4)) {
            Image(uiImage: tiny).resizable().interpolation(.high).overlay(.black.opacity(0.55))
        } else {
            Rectangle().fill((Accent(rawValue: accent)?.color ?? Color(hex: Int(accent, radix: 16) ?? 0x5B4BC4)).gradient).overlay(.black.opacity(0.3))
        }
    }
}

extension Glance.Item {
    var progress: Double { duration > 0 ? position / duration : 0 }
    var left: String? { timeLeft(position, of: duration, width: .narrow) }        // "2h 10m left"
    var link: URL { URL(string: "earstead://book")!.appending(path: id) }      // the app's own, so no web page can use it
}
