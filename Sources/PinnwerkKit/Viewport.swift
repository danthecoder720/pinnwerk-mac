import CoreGraphics
import Foundation

/// Der Ausschnitt einer Fläche (S-005 bis S-007): welche Flächenkoordinate in der
/// Mitte des Fensters liegt und wie stark gezoomt ist. Flächenkoordinaten sind
/// Punkte bei 100 %, y wächst nach unten.
public struct Viewport: Equatable, Sendable {
    public static let minZoom = 0.1
    public static let maxZoom = 4.0
    /// Stufen für ⌘+ und ⌘−.
    public static let steps: [Double] = [0.1, 0.25, 0.33, 0.5, 0.67, 0.75, 1, 1.25, 1.5, 2, 3, 4]

    public var centerX: Double
    public var centerY: Double
    public private(set) var zoom: Double

    public init(centerX: Double = 0, centerY: Double = 0, zoom: Double = 1) {
        self.centerX = centerX
        self.centerY = centerY
        self.zoom = Self.clamp(zoom)
    }

    public static func clamp(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return 1 }
        return min(max(zoom, minZoom), maxZoom)
    }

    /// Zoomstufe in ganzen Prozent, wie sie die Symbolleiste zeigt.
    public var percent: Int { Int((zoom * 100).rounded()) }

    public func canvasPoint(fromView p: CGPoint, viewSize: CGSize) -> CGPoint {
        CGPoint(x: centerX + (Double(p.x) - Double(viewSize.width) / 2) / zoom,
                y: centerY + (Double(p.y) - Double(viewSize.height) / 2) / zoom)
    }

    public func viewPoint(fromCanvas p: CGPoint, viewSize: CGSize) -> CGPoint {
        CGPoint(x: (Double(p.x) - centerX) * zoom + Double(viewSize.width) / 2,
                y: (Double(p.y) - centerY) * zoom + Double(viewSize.height) / 2)
    }

    public func viewRect(fromCanvas r: CGRect, viewSize: CGSize) -> CGRect {
        let origin = viewPoint(fromCanvas: r.origin, viewSize: viewSize)
        return CGRect(x: origin.x, y: origin.y, width: r.width * zoom, height: r.height * zoom)
    }

    /// Der sichtbare Bereich in Flächenkoordinaten.
    public func visibleCanvasRect(viewSize: CGSize) -> CGRect {
        let w = Double(viewSize.width) / zoom
        let h = Double(viewSize.height) / zoom
        return CGRect(x: centerX - w / 2, y: centerY - h / 2, width: w, height: h)
    }

    /// Verschiebt die Fläche so, dass sie dem Finger folgt (dx, dy in Fensterpunkten).
    public mutating func pan(byViewDelta dx: Double, _ dy: Double) {
        centerX -= dx / zoom
        centerY -= dy / zoom
    }

    /// Zoomt so, dass der Flächenpunkt unter `anchor` (Fensterpunkt) stehen bleibt.
    public mutating func setZoom(_ newZoom: Double, around anchor: CGPoint, viewSize: CGSize) {
        let fixed = canvasPoint(fromView: anchor, viewSize: viewSize)
        zoom = Self.clamp(newZoom)
        centerX = Double(fixed.x) - (Double(anchor.x) - Double(viewSize.width) / 2) / zoom
        centerY = Double(fixed.y) - (Double(anchor.y) - Double(viewSize.height) / 2) / zoom
    }

    /// Nächste Stufe für ⌘+ (up) oder ⌘− (down).
    public func nextStep(up: Bool) -> Double {
        if up { return Self.steps.first { $0 > zoom + 0.001 } ?? Self.maxZoom }
        return Self.steps.last { $0 < zoom - 0.001 } ?? Self.minZoom
    }

    /// „Alles zeigen“: alle Rechtecke passen mit Rand ins Fenster, höchstens 100 %.
    public static func fitting(_ rects: [CGRect], viewSize: CGSize, margin: Double = 40) -> Viewport {
        guard let first = rects.first else { return Viewport() }
        let all = rects.dropFirst().reduce(first) { $0.union($1) }
        let w = max(Double(viewSize.width) - 2 * margin, 1)
        let h = max(Double(viewSize.height) - 2 * margin, 1)
        let zoom = min(1, w / max(Double(all.width), 1), h / max(Double(all.height), 1))
        return Viewport(centerX: Double(all.midX), centerY: Double(all.midY), zoom: zoom)
    }
}
