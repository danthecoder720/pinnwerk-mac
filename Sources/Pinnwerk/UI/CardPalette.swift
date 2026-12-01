import AppKit
import SwiftUI
import PinnwerkKit

/// Farbwerte zu den Pinnwerk-Farben (Phase 10), je für hell und dunkel.
/// - `fill`: Fläche von Notizzetteln, farbigen Karten und Board-Karten, sanft.
/// - `text`: Schrift auf `fill`, aus derselben Farbfamilie, gut lesbar.
/// - `ink`: kräftig, für Pfeile, Board-Symbole und Werkzeug-Symbole.
/// Eigene Farben, weil das System keine Haftnotiz-Töne kennt; im Dunkelmodus gedämpft,
/// damit nichts grell leuchtet.
nonisolated enum CardPalette {
    private struct Tones { let fill, fillDark, text, textDark, ink, inkDark: UInt32 }

    private static func tones(_ color: CardColor) -> Tones {
        switch color {
        case .sand: Tones(fill: 0xFAEEDA, fillDark: 0x5A3C10, text: 0x633806, textDark: 0xFAEEDA, ink: 0xBA7517, inkDark: 0xEF9F27)
        case .sage: Tones(fill: 0xE1F5EE, fillDark: 0x0B4A3B, text: 0x085041, textDark: 0xE1F5EE, ink: 0x1D9E75, inkDark: 0x5DCAA5)
        case .sky: Tones(fill: 0xE6F1FB, fillDark: 0x0F3C66, text: 0x0C447C, textDark: 0xE6F1FB, ink: 0x378ADD, inkDark: 0x85B7EB)
        case .coral: Tones(fill: 0xFAECE7, fillDark: 0x5E2714, text: 0x712B13, textDark: 0xFAECE7, ink: 0xD85A30, inkDark: 0xF0997B)
        case .lavender: Tones(fill: 0xEEEDFE, fillDark: 0x332D78, text: 0x3C3489, textDark: 0xEEEDFE, ink: 0x7F77DD, inkDark: 0xAFA9EC)
        case .rose: Tones(fill: 0xFBEAF0, fillDark: 0x5C1F36, text: 0x72243E, textDark: 0xFBEAF0, ink: 0xD4537E, inkDark: 0xED93B1)
        }
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light)
        }
    }

    /// Fläche; ohne Farbe die normale Kartenfläche.
    static func fill(_ color: CardColor?) -> NSColor {
        guard let color else { return .controlBackgroundColor }
        let t = tones(color)
        return dynamic(t.fill, t.fillDark)
    }

    /// Hintergrund eines Boards in einer Farbe (S-058): hell wie `fill`, dunkel gedämpft.
    static func boardBackground(_ color: CardColor?) -> NSColor {
        guard let color else { return board }
        let t = tones(color)
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? rgb(t.fillDark).blended(withFraction: 0.55, of: rgb(0x1E1E1C)) ?? rgb(t.fillDark)
                : rgb(t.fill)
        }
    }

    /// Schrift auf `fill`.
    static func text(_ color: CardColor?) -> NSColor {
        guard let color else { return .labelColor }
        let t = tones(color)
        return dynamic(t.text, t.textDark)
    }

    /// Zweite Schriftebene auf `fill` (z. B. „3 Karten“ unter dem Board-Namen).
    static func secondaryText(_ color: CardColor?) -> NSColor {
        guard color != nil else { return .secondaryLabelColor }
        return text(color).withAlphaComponent(0.72)
    }

    /// Kräftige Farbe; ohne Farbe ein ruhiges Graphit.
    static func ink(_ color: CardColor?) -> NSColor {
        guard let color else { return dynamic(0x5F5E5A, 0xB4B2A9) }
        let t = tones(color)
        return dynamic(t.ink, t.inkDark)
    }

    /// Farbe eines Strichs (S-044): ohne Farbe schwarz, im Dunkelmodus weiß.
    static func pen(_ color: CardColor?) -> NSColor {
        color.map(ink) ?? .labelColor
    }

    /// Rand eines Notizzettels: etwas dunkler als seine Fläche, statt grauer Linie.
    static func border(_ color: CardColor) -> NSColor {
        let t = tones(color)
        return dynamic(t.fill, t.fillDark).blended(withFraction: 0.18, of: dynamic(t.ink, t.inkDark)) ?? .separatorColor
    }

    /// Die Fläche des Boards: leicht warm statt reinweiß, im Dunkeln ein warmes Fast-Schwarz.
    static let board = dynamic(0xF5F4F0, 0x1E1E1C)

    /// Rundes Farbmuster für Menüs („Farbe ▸ Sand“).
    static func swatch(_ color: CardColor?, size: CGFloat = 12) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            (color.map(ink) ?? .controlBackgroundColor).setFill()
            circle.fill()
            NSColor.separatorColor.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
    }
}

extension CardColor {
    /// SwiftUI-Farbe für Symbole (Seitenleiste, Werkzeugleiste).
    var inkColor: Color { Color(nsColor: CardPalette.ink(self)) }
}

/// Schriftarten der Karten (S-061). Alle stammen aus macOS: Handschrift ist „Noteworthy“,
/// Serif die Systemschrift „New York“, Mono die Systemschrift „SF Mono“.
nonisolated enum CardFonts {
    /// Grundgröße je Schrift: Handschrift und Serif wirken bei gleicher Punktzahl kleiner.
    static func size(_ font: CardFont, base: CGFloat = CardLayer.fontSize) -> CGFloat {
        switch font {
        case .system: base
        case .hand: base + 2
        case .serif: base + 1
        case .mono: base - 0.5
        }
    }

    static func font(_ font: CardFont, base: CGFloat = CardLayer.fontSize, weight: NSFont.Weight = .regular) -> NSFont {
        let size = size(font, base: base)
        switch font {
        case .system:
            return .systemFont(ofSize: size, weight: weight)
        case .hand:
            let name = weight >= .semibold ? "Noteworthy-Bold" : "Noteworthy-Light"
            return NSFont(name: name, size: size) ?? NSFont(name: "Chalkboard SE", size: size) ?? .systemFont(ofSize: size, weight: weight)
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        case .mono:
            return .monospacedSystemFont(ofSize: size, weight: weight)
        }
    }
}
