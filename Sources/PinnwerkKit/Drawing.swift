import CoreGraphics
import Foundation
import SwiftData

/// Die Stifte zum Zeichnen auf der Fläche (Phase 10b, S-044). Der Radierer ist kein Stift,
/// sondern ein Werkzeug der Fläche: Er löscht ganze Striche.
public enum Pen: String, CaseIterable, Codable, Sendable {
    case fineliner, marker, highlighter

    public var title: String {
        switch self {
        case .fineliner: "Fineliner"
        case .marker: "Marker"
        case .highlighter: "Leuchtstift"
        }
    }

    /// Strichbreite in Punkten der Fläche (bei 100 % Zoom).
    public var width: Double {
        switch self {
        case .fineliner: 2
        case .marker: 6
        case .highlighter: 18
        }
    }

    /// Der Leuchtstift ist durchscheinend, damit Text darunter lesbar bleibt.
    public var opacity: Double { self == .highlighter ? 0.4 : 1 }

    /// Farbe, mit der ein Stift beim ersten Mal zeichnet; nil heißt die Schriftfarbe.
    public var defaultColor: CardColor? {
        switch self {
        case .fineliner: nil
        case .marker: .coral
        case .highlighter: .sand
        }
    }

    /// Liest einen gespeicherten Namen; Unbekanntes zeichnet wie ein Fineliner.
    public static func named(_ raw: String) -> Pen { Pen(rawValue: raw) ?? .fineliner }
}

/// Geometrie der Striche (S-044). Ein Strich ist eine Karte der Art `.stroke`. Ihre Punkte
/// liegen auf das Kartenrechteck bezogen (0 bis 1, ohne den Rand für die Strichbreite), damit
/// Verschieben nur x und y ändert und Größe ändern den Strich mitstreckt.
public enum StrokeGeometry {
    /// Rand um die Punkte, damit die Strichbreite in die Karte passt.
    public static func padding(for pen: Pen) -> Double { pen.width / 2 + 2 }

    /// Punkte als kompakte Daten: je Punkt zwei Float32, Little Endian.
    public static func encode(_ points: [CGPoint]) -> Data {
        var data = Data(capacity: points.count * 8)
        for p in points {
            for v in [Float32(p.x), Float32(p.y)] {
                withUnsafeBytes(of: v.bitPattern.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    public static func decode(_ data: Data) -> [CGPoint] {
        let count = data.count / 8
        guard count > 0 else { return [] }
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        data.withUnsafeBytes { raw in
            for i in 0..<count {
                let x = Float32(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: UInt32.self)))
                let y = Float32(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8 + 4, as: UInt32.self)))
                points.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
            }
        }
        return points
    }

    /// Aus Punkten auf der Fläche: das Kartenrechteck und die bezogenen Punkte.
    /// nil ohne Punkte. Ein einzelner Punkt wird ein Tupfer.
    public static func make(points: [CGPoint], pen: Pen) -> (rect: CGRect, ink: Data)? {
        guard let first = points.first else { return nil }
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        // Mindestens 1 Punkt breit und hoch, damit eine gerade Linie sich teilen lässt.
        let w = max(maxX - minX, 1), h = max(maxY - minY, 1)
        let inner = CGRect(x: minX - (w - (maxX - minX)) / 2, y: minY - (h - (maxY - minY)) / 2, width: w, height: h)
        let pad = padding(for: pen)
        let normalized = points.map { CGPoint(x: ($0.x - inner.minX) / w, y: ($0.y - inner.minY) / h) }
        return (inner.insetBy(dx: -pad, dy: -pad), encode(normalized))
    }

    /// Die bezogenen Punkte zurück auf die Fläche, für das Kartenrechteck `rect`.
    public static func points(_ normalized: [CGPoint], in rect: CGRect, pen: Pen) -> [CGPoint] {
        let pad = padding(for: pen)
        let inner = rect.insetBy(dx: pad, dy: pad)
        let w = max(inner.width, 0), h = max(inner.height, 0)
        return normalized.map { CGPoint(x: inner.minX + $0.x * w, y: inner.minY + $0.y * h) }
    }

    /// Punkte, die kaum etwas zur Form beitragen, fallen weg (Ramer-Douglas-Peucker).
    /// `tolerance` in Punkten der Fläche.
    public static func simplified(_ points: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            var index = a, far: CGFloat = 0
            for i in (a + 1)..<b {
                let d = ArrowGeometry.distance(from: points[i], toSegment: points[a], points[b])
                if d > far { far = d; index = i }
            }
            if far > tolerance {
                keep[index] = true
                stack.append((a, index))
                stack.append((index, b))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    /// Weicher Pfad durch die Punkte: Bögen durch die Mitten zwischen zwei Punkten.
    public static func path(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            // Ein Tupfer: eine Linie der Länge fast null, die runde Kappe macht einen Punkt daraus.
            path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
            return path
        }
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// Kürzester Abstand von `p` zum Linienzug, fürs Anklicken und den Radierer.
    public static func distance(from p: CGPoint, toPolyline points: [CGPoint]) -> CGFloat {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return hypot(p.x - first.x, p.y - first.y) }
        var best = CGFloat.infinity
        for i in 0..<(points.count - 1) {
            best = min(best, ArrowGeometry.distance(from: p, toSegment: points[i], points[i + 1]))
        }
        return best
    }

    /// Berührt die Strecke `a`–`b` (Weg des Radierers) mit Radius `radius` den Linienzug?
    /// Geprüft wird in Schritten von höchstens `radius`, damit schnelle Bewegungen nichts überspringen.
    public static func touches(_ points: [CGPoint], from a: CGPoint, to b: CGPoint, radius: CGFloat) -> Bool {
        let length = hypot(b.x - a.x, b.y - a.y)
        let steps = max(1, Int((length / max(radius, 0.5)).rounded(.up)))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            if distance(from: p, toPolyline: points) <= radius { return true }
        }
        return false
    }
}

extension StrokeGeometry {
    /// Eine neue Strich-Karte aus Punkten der Fläche (noch ohne Board und zIndex).
    public static func card(points: [CGPoint], pen: Pen, color: CardColor?) -> Card? {
        guard let (rect, ink) = make(points: points, pen: pen) else { return nil }
        let card = Card(kind: .stroke, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        card.pen = pen.rawValue
        card.ink = ink
        card.color = color?.rawValue ?? ""
        return card
    }
}
