import SwiftUI

extension Color {
    /// The icon's indigo. The welcome and trial pages keep it whatever the highlight color is.
    static let brand = Color(hex: 0x5B4BC4)
    fileprivate static let shelf = Color(hex: 0x4A3BA8), ink = Color(hex: 0x2B2560), paper = Color(hex: 0xF7F1E5)
    fileprivate static let coral = Color(hex: 0xE4674B), sun = Color(hex: 0xF2B84B), mint = Color(hex: 0x8FC7B5)

    private init(hex: Int) {
        self.init(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// The first page of the App Store version: what the app is, then the trial.
struct WelcomeView: View {
    let next: () -> Void
    @State private var worn = false
    @ScaledMetric(relativeTo: .largeTitle) private var title = 40
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    Listening(worn: worn).scaledArt(min(0.46, page.size.width / 860))
                        .frame(maxWidth: .infinity, minHeight: 300, maxHeight: .infinity, alignment: .bottom)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your audiobooks, anywhere").font(.system(size: title, weight: .bold)).kerning(-0.8)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("Download books from your own Jellyfin server, then listen offline. Earstead always keeps your place.")
                            .font(.title3).fixedSize(horizontal: false, vertical: true)
                        Button(action: next) {
                            Text("Get started").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16).contentShape(.capsule)
                        }
                        .foregroundStyle(Color.brand).background(.white, in: .capsule)
                        .buttonStyle(.plain).padding(.top, 16)
                    }
                    .foregroundStyle(.white).frame(maxWidth: 500, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                    .background { Color.shelf.padding(.bottom, -1000) }     // the shelf runs off the bottom of the screen
                }
                .frame(minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Color.brand.ignoresSafeArea() }
        .onAppear { withAnimation(still ? nil : .spring(duration: 0.9, bounce: 0.3).delay(0.2)) { worn = true } }
    }
}

/// The App Store header's picture: five books wearing headphones, drawn 740 points wide.
struct Listening: View {
    var worn = true     // false: the headphones are still up in the air

    var body: some View {
        Spines(count: 5, lit: 5).frame(width: 740, height: 660, alignment: .bottom)
            .overlay { Phones().offset(y: worn ? 0 : -220).opacity(worn ? 1 : 0) }
    }
}

/// Books side by side on the shelf. On the trial page there is one for each day, and the days gone by are faded.
struct Spines: View {
    let count, lit: Int
    private static let books: [(width: CGFloat, height: CGFloat, color: Color, band: Color, bands: [(y: CGFloat, height: CGFloat)])] = [
        (84, 404, .sun, .ink, [(334, 12), (358, 12)]), (108, 462, .paper, .coral, [(70, 96)]), (68, 430, .ink, .sun, [(330, 12)]),
        (110, 486, .coral, .paper, [(56, 14), (404, 14)]), (78, 418, .mint, .ink, [(46, 30)]), (96, 448, .sun, .coral, [(60, 60)]),
        (72, 396, .paper, .ink, [(300, 12), (324, 12)])]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                let book = Self.books[i]
                book.color.frame(width: book.width, height: book.height)
                    .overlay(alignment: .top) {
                        ZStack(alignment: .top) {
                            ForEach(book.bands, id: \.y) { book.band.frame(height: $0.height).padding(.top, $0.y) }
                        }
                    }
                    .opacity(i < lit ? 1 : 0.25)
            }
        }
    }
}

private struct Phones: View {
    var body: some View {
        Canvas { g, size in
            let mid = size.width / 2, y = size.height - 300, r: CGFloat = 322
            var band = Path()
            band.move(to: CGPoint(x: mid - r, y: y + 60))
            band.addLine(to: CGPoint(x: mid - r, y: y))
            band.addArc(center: CGPoint(x: mid, y: y), radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            band.addLine(to: CGPoint(x: mid + r, y: y + 60))
            g.stroke(band, with: .color(.white), lineWidth: 44)
            for side: CGFloat in [-1, 1] {
                g.fill(Path(roundedRect: CGRect(x: mid + side * 249 - 26, y: y - 6, width: 52, height: 212), cornerRadius: 20), with: .color(.ink))
                g.fill(Path(roundedRect: CGRect(x: mid + side * 324 - 46, y: y - 40, width: 92, height: 280), cornerRadius: 34), with: .color(.white))
            }
        }
    }
}

extension View {
    /// Draws at full size, then takes up only the scaled size, standing on its bottom edge.
    func scaledArt(_ scale: CGFloat) -> some View {
        ScaledArt(scale: scale) { self.fixedSize().scaleEffect(scale, anchor: .topLeading) }
    }
}

private struct ScaledArt: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let full = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: full.width * scale, height: full.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: .unspecified)
    }
}
