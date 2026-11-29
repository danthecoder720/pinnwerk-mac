import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Der Bilder-Ordner der App (S-015, S-017). Jedes Bild wird beim Hinzufügen kopiert,
/// das Original bleibt unberührt und darf danach verschwinden. Daneben liegt im Unterordner
/// `Vorschau` ein verkleinertes Vorschaubild, damit die Fläche nie volle Originale laden muss.
///
/// Dateinamen sind `<UUID>.<endung>`. Nur solche Dateien gelten als Bilder der App.
/// Kein Netzwerk: Es werden nur Datei-URLs gelesen.
public struct ImageStore: Sendable {
    public let directory: URL
    public var thumbDirectory: URL { directory.appending(path: "Vorschau", directoryHint: .isDirectory) }
    /// Längste Kante der Vorschaubilder auf der Platte, in Pixeln.
    public static let thumbMaxPixels = 1024
    /// Neue Bildkarten sind höchstens so breit (Punkte bei 100 %).
    public static let maxCardWidth = 400.0

    public init(directory: URL) {
        self.directory = directory
    }

    public struct Imported: Sendable, Equatable {
        public var fileName: String
        /// Größe in Pixeln, schon gedreht nach der Ausrichtung in der Datei.
        public var pixelWidth: Int
        public var pixelHeight: Int
    }

    public enum ImportError: Error, Equatable {
        case notAnImage
        case unreadable
    }

    public func fileURL(_ name: String) -> URL { directory.appending(path: name) }
    public func thumbURL(_ name: String) -> URL {
        thumbDirectory.appending(path: (name as NSString).deletingPathExtension + ".png")
    }
    public func exists(_ name: String) -> Bool {
        !name.isEmpty && FileManager.default.fileExists(atPath: fileURL(name).path)
    }

    // MARK: Prüfen

    /// Ist die Datei ein Bild, das die App anzeigen kann? Liest nur den Dateikopf.
    public static func isSupportedImage(_ url: URL) -> Bool {
        info(of: url) != nil
    }

    private static func info(of url: URL) -> (type: UTType, width: Int, height: Int)? {
        guard url.isFileURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return info(of: source)
    }

    private static func info(of source: CGImageSource) -> (type: UTType, width: Int, height: Int)? {
        guard let id = CGImageSourceGetType(source) as String?, let type = UTType(id), type.conforms(to: .image),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0
        else { return nil }
        // Ausrichtung 5 bis 8: Das Bild steht hochkant, Breite und Höhe tauschen.
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? (type, h, w) : (type, w, h)
    }

    // MARK: Hinzufügen

    /// Kopiert eine Bilddatei in den Bilder-Ordner und legt ihr Vorschaubild an.
    public func importFile(at url: URL) throws -> Imported {
        guard let info = Self.info(of: url) else { throw ImportError.notAnImage }
        try prepareDirectories()
        let ext = info.type.preferredFilenameExtension ?? url.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext.isEmpty ? "img" : ext)"
        do {
            try FileManager.default.copyItem(at: url, to: fileURL(name))
        } catch {
            throw ImportError.unreadable
        }
        makeThumbnail(for: name)
        return Imported(fileName: name, pixelWidth: info.width, pixelHeight: info.height)
    }

    /// Speichert Bilddaten (aus der Zwischenablage oder einem Ziehen aus einer App).
    public func importData(_ data: Data) throws -> Imported {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let info = Self.info(of: source)
        else { throw ImportError.notAnImage }
        try prepareDirectories()
        // TIFF aus der Zwischenablage ist riesig: als PNG speichern. Andere Formate bleiben, wie sie sind.
        let name: String
        if info.type.conforms(to: .tiff), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            name = "\(UUID().uuidString).png"
            guard Self.write(image, to: fileURL(name), type: .png) else { throw ImportError.unreadable }
        } else {
            name = "\(UUID().uuidString).\(info.type.preferredFilenameExtension ?? "img")"
            do { try data.write(to: fileURL(name), options: .atomic) } catch { throw ImportError.unreadable }
        }
        makeThumbnail(for: name)
        return Imported(fileName: name, pixelWidth: info.width, pixelHeight: info.height)
    }

    /// Eigene Kopie einer Bilddatei, für eingesetzte und duplizierte Bildkarten (S-023, S-024).
    /// `source` ist ein voller Pfad (aus der Zwischenablage, auch aus einem anderen Board).
    public func duplicate(_ source: URL) throws -> String {
        guard Self.isSupportedImage(source) else { throw ImportError.notAnImage }
        try prepareDirectories()
        let ext = source.pathExtension.isEmpty ? "img" : source.pathExtension
        let name = "\(UUID().uuidString).\(ext)"
        do { try FileManager.default.copyItem(at: source, to: fileURL(name)) } catch { throw ImportError.unreadable }
        makeThumbnail(for: name)
        return name
    }

    private func prepareDirectories() throws {
        try FileManager.default.createDirectory(at: thumbDirectory, withIntermediateDirectories: true)
    }

    // MARK: Vorschau

    /// Legt das Vorschaubild auf der Platte an. Gibt es zurück, wenn es geklappt hat.
    @discardableResult
    public func makeThumbnail(for name: String) -> CGImage? {
        guard let image = Self.downsample(fileURL(name), maxPixels: Self.thumbMaxPixels) else { return nil }
        try? FileManager.default.createDirectory(at: thumbDirectory, withIntermediateDirectories: true)
        Self.write(image, to: thumbURL(name), type: .png)
        return image
    }

    /// Ein Bild in höchstens `maxPixels` an der längsten Kante. Bis zur Größe des Vorschaubilds
    /// kommt es aus der Vorschau (schnell), darüber aus dem Original. Fehlt die Vorschau, wird sie
    /// neu angelegt. Nil, wenn das Bild fehlt oder kaputt ist.
    public func image(_ name: String, maxPixels: Int) -> CGImage? {
        guard exists(name) else { return nil }
        if maxPixels > Self.thumbMaxPixels {
            return Self.downsample(fileURL(name), maxPixels: maxPixels)
        }
        if let image = Self.downsample(thumbURL(name), maxPixels: maxPixels) { return image }
        guard makeThumbnail(for: name) != nil else { return nil }
        return Self.downsample(thumbURL(name), maxPixels: maxPixels)
    }

    public static func downsample(_ url: URL, maxPixels: Int) -> CGImage? {
        guard url.isFileURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    @discardableResult
    private static func write(_ image: CGImage, to url: URL, type: UTType) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    // MARK: Aufräumen

    /// Bilder der App, auf die keine Karte mehr zeigt, samt Vorschau.
    /// Nur Dateien mit UUID-Namen; alles andere im Ordner bleibt unberührt.
    public func orphans(referenced: Set<String>) -> [URL] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: directory.path) else { return [] }
        var result: [URL] = []
        for file in files where Self.isOwnFileName(file) && !referenced.contains(file) {
            result.append(fileURL(file))
            if fm.fileExists(atPath: thumbURL(file).path) { result.append(thumbURL(file)) }
        }
        return result
    }

    public static func isOwnFileName(_ name: String) -> Bool {
        let base = (name as NSString).deletingPathExtension
        return UUID(uuidString: base) != nil && !(name as NSString).pathExtension.isEmpty
    }

    // MARK: Auflösung für die Anzeige

    /// Stufen, in denen die Fläche Bilder lädt. Bei 10 % reichen 128 Pixel je Karte,
    /// bei 100 % die Vorschau; erst stark vergrößert wird das Original gelesen (S-017).
    public static let pixelSteps = [128, 256, 512, 1024, 2048]

    /// Die kleinste Stufe, die für eine Karte dieser Größe auf dem Bildschirm scharf genug ist.
    public static func pixelStep(cardSize: CGSize, zoom: Double, backingScale: Double) -> Int {
        let needed = Double(max(cardSize.width, cardSize.height)) * zoom * backingScale
        return pixelSteps.first { Double($0) >= needed } ?? pixelSteps[pixelSteps.count - 1]
    }

    // MARK: Größe der Karte

    /// Seitenverhältnis des Bildes, höchstens 400 Punkte breit (S-015). Sehr schmale oder
    /// flache Bilder werden auf die Mindestgröße einer Karte gebracht.
    public static func cardSize(pixelWidth: Int, pixelHeight: Int) -> CGSize {
        let w = Double(max(pixelWidth, 1)), h = Double(max(pixelHeight, 1))
        var width = min(w, maxCardWidth)
        var height = width * h / w
        if height > maxCardWidth * 1.5 {
            height = maxCardWidth * 1.5
            width = height * w / h
        }
        return CardGeometry.clampedSize(width: width, height: height)
    }
}
