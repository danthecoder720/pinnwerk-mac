import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Erzeugt einfache Bilder (Himmel, Hügel, Sonne) für Beispieldaten, Selbsttest und Messung.
/// Nur in /tmp-Läufen benutzt; die echten Daten bekommen nie solche Bilder.
enum TestImages {
    @discardableResult
    static func write(to url: URL, width: Int, height: Int, hue: Double, type: UTType = .jpeg) -> Bool {
        guard let image = make(width: width, height: height, hue: hue),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    static func pngData(width: Int, height: Int, hue: Double) -> Data? {
        guard let image = make(width: width, height: height, hue: hue) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func make(width: Int, height: Int, hue: Double) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        func color(_ hue: Double, _ s: Double, _ b: Double) -> CGColor {
            let (r, g, bl) = hsb(hue, s, b)
            return CGColor(red: r, green: g, blue: bl, alpha: 1)
        }
        // Himmel: Verlauf von oben nach unten (CoreGraphics zählt von unten).
        let sky = CGGradient(colorsSpace: space, colors: [color(hue, 0.25, 0.98), color(hue, 0.55, 0.85)] as CFArray,
                             locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: h * 0.3), end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation])
        // Sonne
        ctx.setFillColor(color(0.12, 0.5, 1))
        ctx.fillEllipse(in: CGRect(x: w * 0.68, y: h * 0.62, width: h * 0.18, height: h * 0.18))
        // Zwei Hügelketten
        for (i, (top, shade)) in [(0.55, 0.62), (0.38, 0.45)].enumerated() {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: h * top))
            let steps = 6
            for s in 1...steps {
                let x = w * CGFloat(s) / CGFloat(steps)
                let y = h * (top + 0.08 * sin(Double(s) * 1.7 + Double(i) * 2 + hue * 6))
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - w / CGFloat(steps * 2), y: y + h * 0.06))
            }
            path.addLine(to: CGPoint(x: w, y: 0))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(color((hue + 0.33).truncatingRemainder(dividingBy: 1), 0.45, shade))
            ctx.fillPath()
        }
        return ctx.makeImage()
    }

    private static func hsb(_ h: Double, _ s: Double, _ b: Double) -> (Double, Double, Double) {
        let i = Int(h * 6) % 6, f = h * 6 - Double(Int(h * 6))
        let p = b * (1 - s), q = b * (1 - f * s), t = b * (1 - (1 - f) * s)
        switch i {
        case 0: return (b, t, p)
        case 1: return (q, b, p)
        case 2: return (p, b, t)
        case 3: return (p, q, b)
        case 4: return (t, p, b)
        default: return (b, p, q)
        }
    }
}

/// Erzeugt kurze WAV-Dateien (leiser Sinuston) für Beispieldaten, Selbsttest und Messung.
/// Nur in /tmp-Läufen benutzt.
enum TestAudio {
    static func wavData(seconds: Double, frequency: Double = 440) -> Data {
        let rate = 8000
        let samples = Int(Double(rate) * seconds)
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
        for i in 0..<samples {
            let v = Int16(sin(Double(i) / Double(rate) * 2 * .pi * frequency) * 1500)
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    @discardableResult
    static func write(to url: URL, seconds: Double) -> Bool {
        (try? wavData(seconds: seconds).write(to: url)) != nil
    }
}
