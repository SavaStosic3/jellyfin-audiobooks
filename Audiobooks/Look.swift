import SwiftUI

/// How the app looks now: the theme, and the highlight color Standard has. A view that uses one of its colors or fonts
/// is drawn again when it changes. The colors are nil in Standard, where iOS's own stay.
@Observable
final class Look {
    static let shared = Look()

    var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .standard {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme"); dress() }
    }
    var accent = Accent(rawValue: UserDefaults.standard.string(forKey: "accent") ?? "") ?? .indigo {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent") }
    }

    var page: Color? { color(\.page) }
    var card: Color? { color(\.card) }
    var ink: Color? { color(\.ink) }
    var sub: Color? { color(\.sub) }
    var line: Color? { color(\.line) }
    var onAccent: Color? { color(\.onAccent) }
    var track: Color? { color(\.track) }
    var highlight: Color { color(\.accent) ?? accent.color }

    /// For the widgets, which only need it behind a book with no cover: the highlight color's name, or a hex color.
    var widgetAccent: String { theme.palettes.map { String($0.light.accent, radix: 16) } ?? accent.rawValue }

    private func color(_ pick: (Palette) -> Int) -> Color? { uiColor(pick).map { Color(uiColor: $0) } }

    private func uiColor(_ pick: (Palette) -> Int) -> UIColor? {
        theme.palettes.map { sided(light: pick($0.light), dark: pick($0.dark)) }
    }

    /// A title in the theme's font, at the size of one of iOS's text styles.
    func title(_ style: Font.TextStyle, _ size: CGFloat) -> Font { Self.title(theme, style, size) }

    static func title(_ theme: Theme, _ style: Font.TextStyle, _ size: CGFloat) -> Font {
        if let name = theme.font { return .custom(name, size: size, relativeTo: style) }
        return .system(style, design: theme == .page ? .serif : .default).weight(size > 17 ? .bold : .semibold)
    }

    /// UIKit draws the pages' titles and the segmented controls, and gets the theme's colors and font for them here:
    /// new ones from `appearance()`, and the bars on screen one by one. Segmented controls are made anew, by their id.
    func dress() {
        func title(_ size: CGFloat) -> UIFont? {
            if let name = theme.font { return UIFont(name: name, size: size) }
            let plain = UIFont.systemFont(ofSize: size, weight: size > 17 ? .bold : .semibold)
            return theme == .page ? plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } : nil
        }
        func text(_ font: UIFont?, _ color: UIColor?) -> [NSAttributedString.Key: Any]? {
            guard let font, let color else { return nil }
            return [.font: font, .foregroundColor: color]
        }
        let ink = uiColor(\.ink)
        let large = text(title(34).map { UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: $0) }, ink), small = text(title(17), ink)
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for bar in [UINavigationBar.appearance()] + windows.flatMap(bars) {
            (bar.largeTitleTextAttributes, bar.titleTextAttributes) = (large, small)
        }
        let segments = UISegmentedControl.appearance()
        (segments.selectedSegmentTintColor, segments.backgroundColor) = (uiColor(\.accent), uiColor(\.line))
        segments.setTitleTextAttributes(text(.systemFont(ofSize: 13, weight: .medium), ink), for: .normal)
        segments.setTitleTextAttributes(text(.systemFont(ofSize: 13, weight: .semibold), uiColor(\.onAccent)), for: .selected)
    }

    private func bars(in view: UIView) -> [UINavigationBar] {
        (view as? UINavigationBar).map { [$0] } ?? view.subviews.flatMap(bars)
    }
}

/// Not on the main actor, because iOS asks for the side from any thread.
private nonisolated func sided(light: Int, dark: Int) -> UIColor {
    UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) }
}

extension View {
    /// A list or form on the theme's page. Its rows need `themedRows`.
    func themedPage() -> some View {
        scrollContentBackground(Look.shared.page == nil ? .automatic : .hidden)
            .background { Look.shared.page?.ignoresSafeArea() }
    }

    /// Around a list's rows: a color set on one of them still wins. Standard's rows are left alone, not given a nil
    /// background: after one, a list on screen takes the first theme's color and keeps it through every other.
    @ViewBuilder func themedRows() -> some View {
        if let card = Look.shared.card { listRowBackground(card).listRowSeparatorTint(Look.shared.line) } else { self }
    }

    /// Text in the theme's color.
    @ViewBuilder func inked() -> some View {
        if let ink = Look.shared.ink { foregroundStyle(ink) } else { self }
    }

    /// Quieter text in the theme's color. Goes before `.foregroundStyle(.secondary)`, which is for Standard: in a theme
    /// it would only fade the text's color, and be hard to read.
    @ViewBuilder func quiet() -> some View {
        if let sub = Look.shared.sub { foregroundStyle(sub) } else { self }
    }

    /// A filled button's label while the button is on. iOS makes it white, too pale on a theme's highlight in dark mode.
    @ViewBuilder func onHighlight(_ on: Bool) -> some View {
        if on, let color = Look.shared.onAccent { foregroundStyle(color) } else { self }
    }

    @ViewBuilder func themedSheet() -> some View {
        if let page = Look.shared.page { presentationBackground(page) } else { self }
    }
}

/// A book's cover, or headphones on the highlight colour while it loads or when the server has none.
/// With no size it's a square as big as the space allows.
struct Cover: View {
    let url: URL?
    var size: CGFloat? = 56

    var body: some View {
        let look = Look.shared
        Color.clear
            .frame(width: size, height: size)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "headphones").font(.system(size: (size ?? 220) * 0.38, weight: .semibold)).foregroundStyle(look.onAccent ?? .white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(look.highlight)
                }
            }
            .clipShape(.rect(cornerRadius: (size ?? 150) * look.theme.round))
            .accessibilityHidden(true)
    }
}
