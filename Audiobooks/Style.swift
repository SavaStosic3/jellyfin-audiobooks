import SwiftUI

/// The app's mark: a ring, in indigo, around headphones. scripts/icon draws the app icon from it, with square corners.
struct AppMark: View {
    var size: CGFloat = 84
    var corner: CGFloat = 0.225

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.55, green: 0.4, blue: 1), Color(red: 0.33, green: 0.2, blue: 0.86)],
                           startPoint: .top, endPoint: .bottom)
            Circle().stroke(.white.opacity(0.3), lineWidth: size * 0.065).padding(size * 0.16)
            Circle().trim(from: 0, to: 0.72).stroke(.white, style: StrokeStyle(lineWidth: size * 0.065, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(size * 0.16)
            Headphones().fill(.white).frame(width: size * 0.36, height: size * 0.36)
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * corner))
        .accessibilityHidden(true)
    }
}

/// Our own headphones: a flat-sided band, and an ear cup with a separate cushion on each side. Drawn here because
/// Apple doesn't allow its SF Symbols in app icons or logos.
nonisolated struct Headphones: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var band = Path()
        band.move(to: CGPoint(x: 0.13 * w, y: 0.56 * h))
        band.addLine(to: CGPoint(x: 0.13 * w, y: 0.45 * h))
        band.addArc(center: CGPoint(x: 0.5 * w, y: 0.45 * h), radius: 0.37 * w, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        band.addLine(to: CGPoint(x: 0.87 * w, y: 0.56 * h))
        var p = band.strokedPath(StrokeStyle(lineWidth: 0.1 * w))
        func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            p = p.union(Path(roundedRect: CGRect(x: x * w, y: y * h, width: width * w, height: height * h), cornerRadius: 0.06 * w))
        }
        block(0.02, 0.54, 0.18, 0.38)       // cups
        block(0.80, 0.54, 0.18, 0.38)
        block(0.24, 0.58, 0.11, 0.30)       // cushions
        block(0.65, 0.58, 0.11, 0.30)
        return p.offsetBy(dx: r.minX, dy: r.minY)
    }
}

/// Light, dark, or whatever the iPhone is set to.
enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .light ? .light : self == .dark ? .dark : nil }
}

/// The highlight colours to choose from.
enum Accent: String, CaseIterable {
    case indigo, blue, teal, green, orange, red, pink
    var color: Color {
        switch self {
        case .indigo: .indigo
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        }
    }
}

/// A book's cover, or headphones on the highlight colour while it loads or when the server has none.
/// With no size it's a square as big as the space allows.
struct Cover: View {
    let url: URL?
    var size: CGFloat? = 56

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "headphones").font(.system(size: (size ?? 220) * 0.38, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.tint)
                }
            }
            .clipShape(.rect(cornerRadius: size.map { $0 * 0.16 } ?? 24))
            .accessibilityHidden(true)
    }
}

/// A thin line filled to `progress`, on a faint track.
struct Bar: View {
    let progress: Double
    var color = AnyShapeStyle(.tint)

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.25))
                Capsule().fill(color).frame(width: g.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// A ring filled to `progress`. The number beside or inside it carries the meaning.
struct Ring: View {
    let progress: Double
    var width: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(.tint.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(.tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }
}

/// "312 MB".
func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

/// "2 hr, 10 min left" once started, else the length. Nil when that isn't known.
func timeLeft(_ position: Double, of length: Double, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String? {
    guard length > 0 else { return nil }
    return position > 0 ? duration(max(length - position, 60), width: width) + " left" : duration(length, width: width)
}

/// "12 hr, 5 min".
func duration(_ seconds: Double, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: width))
}
