import CoreGraphics
import Foundation
import SwiftData

/// Die Farben von Pinnwerk (Phase 10): sanfte Töne für Notizzettel, Karten und Boards,
/// kräftigere für Pfeile. Gespeichert wird nur der Name (`rawValue`); leer heißt „ohne Farbe“.
/// Die eigentlichen Farbwerte für hell und dunkel liegen in der App (Palette).
public enum CardColor: String, CaseIterable, Codable, Sendable {
    case sand, sage, sky, coral, lavender, rose

    public var title: String {
        switch self {
        case .sand: "Sand"
        case .sage: "Salbei"
        case .sky: "Himmel"
        case .coral: "Koralle"
        case .lavender: "Lavendel"
        case .rose: "Rosé"
        }
    }

    /// Liest einen gespeicherten Namen; unbekannte oder leere Namen heißen „ohne Farbe“.
    public static func named(_ raw: String) -> CardColor? { CardColor(rawValue: raw) }

    /// Boards ohne eigene Farbe bekommen trotzdem eine, fest aus ihrer ID abgeleitet,
    /// damit die Seitenleiste farbig ist, ohne dass Pinnwerk etwas in die Daten schreibt.
    public static func automatic(for id: UUID) -> CardColor {
        let sum = withUnsafeBytes(of: id.uuid) { $0.reduce(0) { $0 &+ Int($1) } }
        return allCases[sum % allCases.count]
    }

    /// Board-Farbe: die gewählte oder die automatische.
    public static func forBoard(raw: String, id: UUID) -> CardColor {
        named(raw) ?? automatic(for: id)
    }
}

/// Symbole, die man einem Board geben kann (S-043). Alle aus SF Symbols von Apple.
public enum BoardSymbol {
    public static let standard = "square.on.square"
    public static let all: [(name: String, title: String)] = [
        (standard, "Standard"),
        ("lightbulb", "Glühbirne"),
        ("star", "Stern"),
        ("heart", "Herz"),
        ("house", "Haus"),
        ("briefcase", "Aktentasche"),
        ("book", "Buch"),
        ("graduationcap", "Doktorhut"),
        ("airplane", "Flugzeug"),
        ("map", "Karte"),
        ("leaf", "Blatt"),
        ("fork.knife", "Besteck"),
        ("music.note", "Note"),
        ("camera", "Kamera"),
        ("paintpalette", "Farbpalette"),
        ("gift", "Geschenk"),
    ]

    /// Gespeicherter Name oder das Standardsymbol, wenn er leer oder unbekannt ist.
    public static func resolved(_ raw: String) -> String {
        all.contains { $0.name == raw } ? raw : standard
    }
}

/// Geometrie der Pfeile zwischen Karten (S-041).
public enum ArrowGeometry {
    /// Abstand zwischen Pfeilende und Kartenrand.
    public static let gap = 6.0
    /// Länge der Pfeilspitze.
    public static let headLength = 12.0
    public static let lineWidth = 2.0

    /// Anfang und Ende des Pfeils: auf der Verbindungslinie der Kartenmitten, am Rand der
    /// Karten abgeschnitten, mit etwas Abstand. nil, wenn sich die Karten überlappen.
    public static func endpoints(from a: CGRect, to b: CGRect) -> (start: CGPoint, end: CGPoint)? {
        guard !a.intersects(b) else { return nil }
        let ca = CGPoint(x: a.midX, y: a.midY), cb = CGPoint(x: b.midX, y: b.midY)
        let dx = cb.x - ca.x, dy = cb.y - ca.y
        guard let ta = exit(of: a, dx: dx, dy: dy), let tb = exit(of: b, dx: -dx, dy: -dy) else { return nil }
        let length = hypot(dx, dy)
        let g = gap / length
        let s = ta + g, e = 1 - tb - g
        guard e > s else { return nil }
        return (CGPoint(x: ca.x + dx * s, y: ca.y + dy * s), CGPoint(x: ca.x + dx * e, y: ca.y + dy * e))
    }

    /// Anteil der Strecke (dx, dy) ab der Mitte von `r`, an dem sie den Rand verlässt.
    private static func exit(of r: CGRect, dx: CGFloat, dy: CGFloat) -> CGFloat? {
        guard dx != 0 || dy != 0 else { return nil }
        let tx = dx == 0 ? CGFloat.infinity : (r.width / 2) / abs(dx)
        let ty = dy == 0 ? CGFloat.infinity : (r.height / 2) / abs(dy)
        return min(tx, ty)
    }

    /// Kürzester Abstand von `p` zur Strecke `a`–`b`, für das Anklicken eines Pfeils.
    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// Linie und gefüllte Spitze als ein Pfad (die Linie endet am Fuß der Spitze).
    public static func path(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat = lineWidth,
                            headLength: CGFloat = headLength) -> CGPath {
        let path = CGMutablePath()
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return path }
        let ux = dx / length, uy = dy / length
        let head = min(headLength, length * 0.6)
        let base = CGPoint(x: end.x - ux * head, y: end.y - uy * head)
        let line = CGMutablePath()
        line.move(to: start)
        line.addLine(to: base)
        path.addPath(line.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 1))
        let half = head * 0.55
        path.move(to: end)
        path.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        path.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        path.closeSubpath()
        return path
    }
}

extension ArrowGeometry {
    /// Beim Start: löscht Pfeile, deren Karten es nicht mehr gibt oder die in einem anderen
    /// Board liegen. Während Pinnwerk läuft, bleiben sie für ⌘Z erhalten (nur unsichtbar).
    @discardableResult
    public static func removeDangling(in context: ModelContext) -> Int {
        guard let all = try? context.fetch(FetchDescriptor<Card>()) else { return 0 }
        var boardOf: [UUID: UUID] = [:]
        for card in all where !card.isDeleted && card.kind != .arrow { boardOf[card.uid] = card.board?.uid }
        var removed = 0
        for arrow in all where !arrow.isDeleted && arrow.kind == .arrow {
            let home = arrow.board?.uid
            let ok = arrow.fromCard.flatMap { boardOf[$0] } == home && arrow.toCard.flatMap { boardOf[$0] } == home
                && home != nil && arrow.fromCard != arrow.toCard
            if !ok {
                context.delete(arrow)
                removed += 1
            }
        }
        return removed
    }
}

extension CardGeometry {
    /// Neuer Notizzettel: quadratischer als eine Textkarte (S-039).
    public static let noteSize = CGSize(width: 180, height: 160)

    public static func newNoteRect(at point: CGPoint) -> CGRect {
        CGRect(x: point.x - noteSize.width / 2, y: point.y - noteSize.height / 2,
               width: noteSize.width, height: noteSize.height)
    }
}
