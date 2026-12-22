import SwiftUI

/// The app's mark, as on its icon: a ring, in indigo, around headphones.
struct AppMark: View {
    var size: CGFloat = 84

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.55, green: 0.4, blue: 1), Color(red: 0.33, green: 0.2, blue: 0.86)],
                           startPoint: .top, endPoint: .bottom)
            Circle().stroke(.white.opacity(0.3), lineWidth: size * 0.065).padding(size * 0.16)
            Circle().trim(from: 0, to: 0.72).stroke(.white, style: StrokeStyle(lineWidth: size * 0.065, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(size * 0.16)
            Image(systemName: "headphones").font(.system(size: size * 0.28, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.225))
        .accessibilityHidden(true)
    }
}

/// A book's cover, or headphones on indigo while it loads or when the server has none.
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
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.indigo.gradient)
                }
            }
            .clipShape(.rect(cornerRadius: size.map { $0 * 0.16 } ?? 24))
            .accessibilityHidden(true)
    }
}

/// A thin line filled to `progress`, on a faint track.
struct Bar: View {
    let progress: Double
    var color = Color.indigo        // the app's tint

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
    let color: Color
    var width: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.snappy, value: progress)
        .accessibilityHidden(true)
    }
}

/// "312 MB".
func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

/// "12 hr, 5 min".
func duration(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}
