import CoreGraphics
import Foundation

// Gestalten (S-058 bis S-061): Hintergründe, Sticker, Formen, Schriftarten.
// Nur Daten und Geometrie; gezeichnet wird in der App.

/// Muster der Fläche eines Boards (S-058). Leer gespeichert = Punkte.
public enum BoardPattern: String, CaseIterable, Sendable {
    case dots = "", lines, grid, plain

    public var title: String {
        switch self {
        case .dots: "Punkte"
        case .lines: "Linien"
        case .grid: "Karo"
        case .plain: "Leer"
        }
    }

    public var symbol: String {
        switch self {
        case .dots: "circle.grid.3x3"
        case .lines: "line.3.horizontal"
        case .grid: "squareshape.split.3x3"
        case .plain: "square"
        }
    }

    public static func named(_ raw: String) -> BoardPattern { BoardPattern(rawValue: raw) ?? .dots }
}

/// Schriftart einer Karte (S-061). Leer gespeichert = Systemschrift.
public enum CardFont: String, CaseIterable, Sendable {
    case system = "", hand, serif, mono

    public var title: String {
        switch self {
        case .system: "Standard"
        case .hand: "Handschrift"
        case .serif: "Serif"
        case .mono: "Mono"
        }
    }

    public static func named(_ raw: String) -> CardFont { CardFont(rawValue: raw) ?? .system }

    /// Karten, deren Text eine eigene Schrift haben kann.
    public static func applies(to kind: CardKind) -> Bool { [.text, .shape, .column, .tasks, .timeline, .kanban].contains(kind) }
}

/// Form einer Formkarte (S-060).
public enum ShapeKind: String, CaseIterable, Sendable {
    case circle, rectangle, cloud, bubble

    public var title: String {
        switch self {
        case .circle: "Kreis"
        case .rectangle: "Rechteck"
        case .cloud: "Wolke"
        case .bubble: "Sprechblase"
        }
    }

    public var symbol: String {
        switch self {
        case .circle: "circle"
        case .rectangle: "rectangle"
        case .cloud: "cloud"
        case .bubble: "bubble.left"
        }
    }

    public static func named(_ raw: String) -> ShapeKind { ShapeKind(rawValue: raw) ?? .rectangle }

    /// Startgröße einer neuen Form.
    public var defaultSize: CGSize {
        switch self {
        case .circle: CGSize(width: 160, height: 160)
        case .rectangle: CGSize(width: 200, height: 120)
        case .cloud: CGSize(width: 220, height: 140)
        case .bubble: CGSize(width: 200, height: 132)
        }
    }
}

public enum ShapeGeometry {
    /// Umriss der Form in einem Rechteck (Ursprung oben links, y nach unten).
    public static func path(_ shape: ShapeKind, in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        switch shape {
        case .circle:
            p.addEllipse(in: r)
        case .rectangle:
            let radius = min(10, min(r.width, r.height) / 2)
            p.addRoundedRect(in: r, cornerWidth: radius, cornerHeight: radius)
        case .cloud:
            // Fünf überlappende Kreise auf einer flachen Grundfläche, als ein Umriss vereinigt.
            let w = r.width, h = r.height
            let circles: [CGRect] = [
                CGRect(x: r.minX, y: r.minY + h * 0.38, width: w * 0.38, height: h * 0.55),
                CGRect(x: r.minX + w * 0.16, y: r.minY + h * 0.12, width: w * 0.42, height: h * 0.6),
                CGRect(x: r.minX + w * 0.40, y: r.minY, width: w * 0.42, height: h * 0.66),
                CGRect(x: r.minX + w * 0.62, y: r.minY + h * 0.30, width: w * 0.38, height: h * 0.58),
                CGRect(x: r.minX + w * 0.18, y: r.minY + h * 0.40, width: w * 0.64, height: h * 0.6),
            ]
            var union = CGPath(ellipseIn: circles[0], transform: nil)
            for c in circles.dropFirst() { union = union.union(CGPath(ellipseIn: c, transform: nil)) }
            p.addPath(union)
        case .bubble:
            // Abgerundeter Körper, unten links eine Spitze.
            let tail = min(24, r.height * 0.25)
            let body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - tail)
            let radius = min(16, min(body.width, body.height) / 2)
            let rounded = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
            let t = CGMutablePath()
            t.move(to: CGPoint(x: r.minX + r.width * 0.18, y: body.maxY - 2))
            t.addLine(to: CGPoint(x: r.minX + r.width * 0.12, y: r.maxY))
            t.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: body.maxY - 2))
            t.closeSubpath()
            p.addPath(rounded.union(t))
        }
        return p
    }

    /// Wo der Text in der Form steht (Flächenpunkte relativ zur Karte).
    public static func textRect(_ shape: ShapeKind, size: CGSize) -> CGRect {
        let r = CGRect(origin: .zero, size: size)
        switch shape {
        case .circle:
            // Größtes Rechteck im Kreis: Kantenlänge / √2.
            let w = size.width / 2.squareRoot(), h = size.height / 2.squareRoot()
            return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h).insetBy(dx: 4, dy: 4)
        case .rectangle:
            return r.insetBy(dx: 12, dy: 12)
        case .cloud:
            return CGRect(x: size.width * 0.18, y: size.height * 0.30, width: size.width * 0.64, height: size.height * 0.56)
        case .bubble:
            let tail = min(24, size.height * 0.25)
            return CGRect(x: 0, y: 0, width: size.width, height: size.height - tail).insetBy(dx: 14, dy: 10)
        }
    }
}

/// Emojis für Sticker (S-059): eine kleine Auswahl, alle anderen über die Zeichenübersicht des Systems.
public enum StickerSet {
    public static let standard = "⭐️"
    public static let all: [String] = [
        "⭐️", "❤️", "👍", "✅", "❗️", "❓", "💡", "🔥",
        "🎉", "📌", "📎", "🗓️", "⏰", "📷", "🎵", "✈️",
        "🏠", "🌲", "🌊", "☀️", "🌧️", "❄️", "🍕", "☕️",
        "😀", "😍", "🤔", "😴", "🙌", "👀", "🚀", "🏁",
    ]
    public static let defaultSize = CGSize(width: 96, height: 96)

    /// Nur das erste Zeichen (ein Emoji kann aus mehreren Unicode-Zeichen bestehen); leer = Stern.
    public static func clean(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map(String.init) ?? standard
    }
}
