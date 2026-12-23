import Foundation

/// The looks to pick from in Settings. Standard is iOS's own colors with a highlight color to choose; the others bring
/// all their colors, for light and for dark, and a font for titles. No UI in here, so the checks can read it.
nonisolated enum Theme: String, CaseIterable, Sendable {
    case standard, page, linen, tide, plum, lamplight, readingRoom

    var name: String { self == .readingRoom ? "Reading Room" : rawValue.capitalized }

    /// The titles' font. Page has iOS's own serif instead, and Standard the usual one.
    var font: String? {
        switch self {
        case .standard, .page: nil
        case .linen: "Palatino-Bold"
        case .tide: "AvenirNext-DemiBold"
        case .plum, .readingRoom: "Baskerville-SemiBold"
        case .lamplight: "Charter-Bold"
        }
    }

    /// How round a cover's corners are, as a share of its width.
    var round: Double {
        switch self {
        case .standard, .tide: 0.16
        case .plum, .lamplight: 0.12
        case .linen: 0.08
        case .page, .readingRoom: 0.05
        }
    }

    /// Nil for Standard.
    var palettes: (light: Palette, dark: Palette)? {
        switch self {
        case .standard: nil
        case .page: (Palette(page: 0xFFFFFF, card: 0xFFFFFF, ink: 0x111111, sub: 0x6B6B6B, line: 0xE2E2E2, accent: 0x111111, onAccent: 0xFFFFFF),
                     Palette(page: 0x000000, card: 0x000000, ink: 0xF4F4F4, sub: 0x9C9C9C, line: 0x2E2E2E, accent: 0xF4F4F4, onAccent: 0x111111))
        case .linen: (Palette(page: 0xEBE5D9, card: 0xF8F4EB, ink: 0x2F2A23, sub: 0x6A6153, line: 0xDED6C6, accent: 0x74553A, onAccent: 0xFFFFFF),
                      Palette(page: 0x1C1813, card: 0x27221B, ink: 0xEFE7D8, sub: 0xA89C88, line: 0x3B342A, accent: 0xD8B78E, onAccent: 0x2A1D0E))
        case .tide: (Palette(page: 0xDDE9EF, card: 0xF7FBFC, ink: 0x15303F, sub: 0x4F6673, line: 0xCFDDE5, accent: 0x1B5E80, onAccent: 0xFFFFFF),
                     Palette(page: 0x0E1B23, card: 0x172832, ink: 0xE3EEF3, sub: 0x8FA7B3, line: 0x2A3F4B, accent: 0x86C5E0, onAccent: 0x0A2532))
        case .plum: (Palette(page: 0xF1E5EA, card: 0xFFFBFC, ink: 0x35202B, sub: 0x735B66, line: 0xE9DAE0, accent: 0x7E3158, onAccent: 0xFFFFFF),
                     Palette(page: 0x1E141A, card: 0x2C1F27, ink: 0xF5E8EE, sub: 0xB59DA8, line: 0x45333D, accent: 0xE5A3C0, onAccent: 0x3A1026))
        case .lamplight: (Palette(page: 0xF4E4CB, card: 0xFEF8EC, ink: 0x3A2814, sub: 0x735B3D, line: 0xEBDABF, accent: 0x95490A, onAccent: 0xFFFFFF),
                          Palette(page: 0x15100A, card: 0x211910, ink: 0xF1DFC2, sub: 0xA99579, line: 0x392D1F, accent: 0xF2A94E, onAccent: 0x2B1700))
        case .readingRoom: (Palette(page: 0xE9E9DA, card: 0xFAF9F0, ink: 0x16382A, sub: 0x55665A, line: 0xDBDAC8, accent: 0x785409, onAccent: 0xFFFFFF),
                            Palette(page: 0x0F241C, card: 0x183328, ink: 0xF0EBDB, sub: 0xA2B6A8, line: 0x2D4C3E, accent: 0xDDB55F, onAccent: 0x1D1503))
        }
    }
}

/// One side of a theme, as hex colors.
nonisolated struct Palette: Sendable {
    let page, card: Int             // behind everything, and the rows and the mini player on it
    let ink, sub, line: Int         // text, quieter text, and the lines between rows
    let accent, onAccent: Int       // the play button and whatever else is highlighted, and a symbol on it

    /// A switch that's on. Its knob is white, so a bright accent is toned down.
    var track: Int { Self.contrast(accent, 0xFFFFFF) < 2.5 ? Self.mix(accent, page, 0.4) : accent }

    /// How well one color stands out on another, from 1 to 21. Text needs 4.5.
    static func contrast(_ a: Int, _ b: Int) -> Double {
        let (x, y) = (brightness(a), brightness(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func brightness(_ hex: Int) -> Double {
        zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { sum, c in
            let v = Double(hex >> c.0 & 255) / 255
            return sum + c.1 * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
        }
    }

    /// `a` with some of `b` in it.
    private static func mix(_ a: Int, _ b: Int, _ part: Double) -> Int {
        [16, 8, 0].reduce(0) { $0 | Int((Double(a >> $1 & 255) * (1 - part) + Double(b >> $1 & 255) * part).rounded()) << $1 }
    }
}
