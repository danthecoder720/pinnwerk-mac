import CoreGraphics
import Foundation

/// Regeln für Lage und Größe von Karten (S-008, S-010, S-011).
public enum CardGeometry {
    public static let minWidth = 80.0
    public static let minHeight = 40.0
    public static let textCardSize = CGSize(width: 220, height: 96)
    /// Größe des Griffs in Fensterpunkten (unabhängig vom Zoom).
    public static let handleSize = 14.0

    public struct Item: Sendable, Equatable {
        public var id: UUID
        public var rect: CGRect
        public var z: Int
        public init(id: UUID, rect: CGRect, z: Int) {
            self.id = id
            self.rect = rect
            self.z = z
        }
    }

    /// Die oberste Karte unter einem Flächenpunkt.
    public static func topmost(at point: CGPoint, in items: [Item]) -> UUID? {
        items.filter { $0.rect.contains(point) }.max { $0.z < $1.z }?.id
    }

    /// zIndex für eine Karte, die nach vorne kommt.
    public static func frontZ(_ items: [Item]) -> Int {
        (items.map(\.z).max() ?? -1) + 1
    }

    /// Neue Textkarte: Der Klickpunkt liegt knapp innerhalb der linken oberen Ecke,
    /// dort, wo man zu tippen beginnt.
    public static func newTextCardRect(at point: CGPoint) -> CGRect {
        CGRect(x: point.x - 20, y: point.y - 18, width: textCardSize.width, height: textCardSize.height)
    }

    /// Größe ändern über den Griff: die linke obere Ecke bleibt, Mindestgröße gilt.
    public static func resized(_ rect: CGRect, bottomRight: CGPoint) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY,
               width: max(minWidth, bottomRight.x - rect.minX),
               height: max(minHeight, bottomRight.y - rect.minY))
    }

    /// Größe ändern mit festem Seitenverhältnis (Bildkarten): die Breite folgt dem Zeiger,
    /// die Höhe dem Bild. Mindestgröße gilt für beide Seiten.
    public static func resizedKeepingAspect(_ rect: CGRect, bottomRight: CGPoint) -> CGRect {
        let ratio = rect.height / max(rect.width, 1)
        var width = max(minWidth, bottomRight.x - rect.minX)
        if width * ratio < minHeight { width = minHeight / ratio }
        return CGRect(x: rect.minX, y: rect.minY, width: width, height: width * ratio)
    }

    /// Neue Linkkarte: Titel und Domain haben Platz, Link-Symbol links.
    public static let linkCardSize = CGSize(width: 240, height: 64)

    /// Mehrere neue Karten auf einmal liegen leicht versetzt übereinander (S-015).
    public static func cascaded(_ origin: CGPoint, index: Int) -> CGPoint {
        CGPoint(x: origin.x + Double(index) * 24, y: origin.y + Double(index) * 24)
    }

    public static func clampedSize(width: Double, height: Double) -> CGSize {
        CGSize(width: max(minWidth, width), height: max(minHeight, height))
    }

    /// Liegt der Flächenpunkt auf dem Griff einer Karte (bei dieser Zoomstufe)?
    public static func isOnHandle(_ point: CGPoint, of rect: CGRect, zoom: Double) -> Bool {
        let size = handleSize / zoom
        let handle = CGRect(x: rect.maxX - size, y: rect.maxY - size, width: size, height: size)
        return handle.insetBy(dx: -2 / zoom, dy: -2 / zoom).contains(point)
    }

    /// S-021: Karten, die ein Auswahlrahmen berührt (auch nur teilweise).
    public static func touching(_ rect: CGRect, in items: [Item]) -> Set<UUID> {
        let r = rect.standardized
        return Set(items.filter { $0.rect.intersects(r) || (r.width == 0 && r.height == 0 && $0.rect.contains(r.origin)) }.map(\.id))
    }

    /// Leserichtung: von oben nach unten, in einer Zeile von links nach rechts (S-026).
    public static func readingOrder(_ items: [Item]) -> [UUID] {
        items.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }.map(\.id)
    }

    public enum Direction: Sendable { case left, right, up, down }

    /// S-026: die nächste Karte in einer Richtung (⌥-Pfeiltasten). Gesucht wird in einem
    /// Kegel von 45° zu beiden Seiten; Karten genau in der Richtung zählen näher als schräge.
    public static func nearest(from id: UUID, _ direction: Direction, in items: [Item]) -> UUID? {
        guard let start = items.first(where: { $0.id == id }) else { return nil }
        let from = CGPoint(x: start.rect.midX, y: start.rect.midY)
        var best: (UUID, Double)?
        for item in items where item.id != id {
            let dx = item.rect.midX - from.x, dy = item.rect.midY - from.y
            let (along, across): (Double, Double) = switch direction {
            case .right: (dx, abs(dy))
            case .left: (-dx, abs(dy))
            case .down: (dy, abs(dx))
            case .up: (-dy, abs(dx))
            }
            guard along > 0, across <= along else { continue }
            let score = along + 2 * across
            if best == nil || score < best!.1 { best = (item.id, score) }
        }
        return best?.0
    }

    /// Eine Textkarte gilt als leer, wenn nur Leerraum darin steht.
    public static func isEmptyText(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }
}

/// Reihenfolge der Boards (S-004).
public enum BoardOrder {
    /// Verschiebt Elemente wie SwiftUIs onMove und gibt die neue Reihenfolge zurück.
    public static func moved<T>(_ items: [T], from source: IndexSet, to destination: Int) -> [T] {
        var result = items
        let moving = source.sorted().map { items[$0] }
        for index in source.sorted(by: >) { result.remove(at: index) }
        let shift = source.filter { $0 < destination }.count
        result.insert(contentsOf: moving, at: destination - shift)
        return result
    }
}
