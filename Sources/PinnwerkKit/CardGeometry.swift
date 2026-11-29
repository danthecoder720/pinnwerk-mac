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
