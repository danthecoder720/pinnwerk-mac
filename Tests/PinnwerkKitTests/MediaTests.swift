import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PinnwerkKit

// Tests für Bild- und Linkkarten (S-015 bis S-020). Jeder Test arbeitet in einem eigenen,
// frischen Ordner unter /tmp, nie im echten Bilder-Ordner der App.

private func tempDir() throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/PinnwerkTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Schreibt ein Testbild (Farbverlauf) in der gewünschten Größe und im gewünschten Format.
private func makeImage(_ url: URL, width: Int, height: Int, type: UTType = .png) throws {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 0.9, green: 0.7, blue: 0.2, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    #expect(CGImageDestinationFinalize(dest))
}

@Test("S-015 Das Bild wird in den Bilder-Ordner kopiert, das Original darf danach verschwinden")
func importCopies() throws {
    let dir = try tempDir()
    let original = dir.appending(path: "Urlaub.jpg")
    try makeImage(original, width: 1600, height: 1200, type: .jpeg)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let imported = try store.importFile(at: original)
    #expect(imported.pixelWidth == 1600 && imported.pixelHeight == 1200)
    #expect(imported.fileName.hasSuffix(".jpeg"))
    #expect(ImageStore.isOwnFileName(imported.fileName))
    try FileManager.default.removeItem(at: original)
    #expect(store.exists(imported.fileName))
    #expect(store.image(imported.fileName, maxPixels: 256) != nil)
}

@Test("S-015 Alle unterstützten Formate werden angenommen", arguments: [UTType.png, .jpeg, .heic, .gif, .tiff])
func formats(_ type: UTType) throws {
    let dir = try tempDir()
    let file = dir.appending(path: "bild.\(type.preferredFilenameExtension ?? "x")")
    try makeImage(file, width: 300, height: 200, type: type)
    #expect(ImageStore.isSupportedImage(file))
    let imported = try ImageStore(directory: dir.appending(path: "Images")).importFile(at: file)
    #expect(imported.pixelWidth == 300)
}

@Test("S-015 Keine Bilder: abgelehnt, und im Bilder-Ordner entsteht nichts")
func rejectsNonImages() throws {
    let dir = try tempDir()
    let text = dir.appending(path: "notiz.png")  // falsche Endung, Inhalt ist Text
    try "Kein Bild".write(to: text, atomically: true, encoding: .utf8)
    let pdfLike = dir.appending(path: "liste.txt")
    try "a\nb".write(to: pdfLike, atomically: true, encoding: .utf8)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    for url in [text, pdfLike] {
        #expect(!ImageStore.isSupportedImage(url))
        #expect(throws: ImageStore.ImportError.notAnImage) { try store.importFile(at: url) }
    }
    #expect(throws: ImageStore.ImportError.notAnImage) { try store.importData(Data("Hallo".utf8)) }
    let files = (try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []
    #expect(files.filter { $0 != "Vorschau" }.isEmpty)
}

@Test("S-015 Mehrere Bilder ergeben eigene Dateien und leicht versetzte Karten")
func multipleImages() throws {
    let dir = try tempDir()
    let store = ImageStore(directory: dir.appending(path: "Images"))
    var names = Set<String>()
    for i in 0..<3 {
        let file = dir.appending(path: "b\(i).png")
        try makeImage(file, width: 200, height: 100)
        names.insert(try store.importFile(at: file).fileName)
    }
    #expect(names.count == 3)
    let origin = CGPoint(x: 100, y: 50)
    #expect(CardGeometry.cascaded(origin, index: 0) == origin)
    #expect(CardGeometry.cascaded(origin, index: 2) == CGPoint(x: 148, y: 98))
}

@Test("S-015 Karte im Seitenverhältnis des Bildes, höchstens 400 Punkte breit")
func cardSize() {
    #expect(ImageStore.cardSize(pixelWidth: 4000, pixelHeight: 3000) == CGSize(width: 400, height: 300))
    #expect(ImageStore.cardSize(pixelWidth: 120, pixelHeight: 90) == CGSize(width: 120, height: 90))
    let tall = ImageStore.cardSize(pixelWidth: 1000, pixelHeight: 4000)
    #expect(tall.height == 600 && tall.width == 150)
    let tiny = ImageStore.cardSize(pixelWidth: 10, pixelHeight: 10)
    #expect(tiny.width >= CardGeometry.minWidth && tiny.height >= CardGeometry.minHeight)
}

@Test("S-016 Bilddaten aus der Zwischenablage werden gespeichert, TIFF als PNG")
func importData() throws {
    let dir = try tempDir()
    let file = dir.appending(path: "clip.tiff")
    try makeImage(file, width: 640, height: 480, type: .tiff)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let imported = try store.importData(Data(contentsOf: file))
    #expect(imported.fileName.hasSuffix(".png"))
    #expect(imported.pixelWidth == 640)
    #expect(store.exists(imported.fileName))
}

@Test("S-017 Angezeigt werden verkleinerte Vorschaubilder, nicht die Originale")
func thumbnails() throws {
    let dir = try tempDir()
    let file = dir.appending(path: "gross.png")
    try makeImage(file, width: 3000, height: 2000)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let name = try store.importFile(at: file).fileName
    #expect(FileManager.default.fileExists(atPath: store.thumbURL(name).path))
    let thumb = try #require(ImageStore.downsample(store.thumbURL(name), maxPixels: 4096))
    #expect(max(thumb.width, thumb.height) == ImageStore.thumbMaxPixels)
    let small = try #require(store.image(name, maxPixels: 256))
    #expect(max(small.width, small.height) == 256)
    // Fehlt die Vorschau, wird sie neu angelegt.
    try FileManager.default.removeItem(at: store.thumbURL(name))
    #expect(store.image(name, maxPixels: 512) != nil)
    #expect(FileManager.default.fileExists(atPath: store.thumbURL(name).path))
}

@Test("S-017 Die Auflösung richtet sich nach der Größe auf dem Bildschirm")
func pixelSteps() {
    let card = CGSize(width: 400, height: 300)
    #expect(ImageStore.pixelStep(cardSize: card, zoom: 0.1, backingScale: 2) == 128)
    #expect(ImageStore.pixelStep(cardSize: card, zoom: 1, backingScale: 2) == 1024)
    #expect(ImageStore.pixelStep(cardSize: card, zoom: 4, backingScale: 2) == 2048)
}

@Test("S-017 Eine fehlende Bilddatei führt zu keinem Absturz")
func missingImage() throws {
    let store = ImageStore(directory: try tempDir())
    #expect(!store.exists("4B0C1E7A-0000-0000-0000-000000000000.png"))
    #expect(store.image("4B0C1E7A-0000-0000-0000-000000000000.png", maxPixels: 256) == nil)
    #expect(!store.exists(""))
}

@Test("Aufräumen erfasst nur eigene Bilder, auf die keine Karte zeigt")
func orphans() throws {
    let dir = try tempDir()
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let a = dir.appending(path: "a.png"), b = dir.appending(path: "b.png")
    try makeImage(a, width: 50, height: 50)
    try makeImage(b, width: 50, height: 50)
    let kept = try store.importFile(at: a).fileName
    let orphan = try store.importFile(at: b).fileName
    try "fremd".write(to: store.directory.appending(path: "Notizen.txt"), atomically: true, encoding: .utf8)
    let found = Set(store.orphans(referenced: [kept]).map(\.lastPathComponent))
    #expect(found.contains(orphan))
    #expect(found.contains((orphan as NSString).deletingPathExtension + ".png"))
    #expect(!found.contains(kept) && !found.contains("Notizen.txt"))
}

@Test("Bildkarten behalten beim Ändern der Größe ihr Seitenverhältnis")
func keepAspect() {
    let r = CGRect(x: 10, y: 10, width: 400, height: 300)
    let bigger = CardGeometry.resizedKeepingAspect(r, bottomRight: CGPoint(x: 810, y: 20))
    #expect(bigger.width == 800 && bigger.height == 600)
    let small = CardGeometry.resizedKeepingAspect(r, bottomRight: CGPoint(x: 0, y: 0))
    #expect(small.width >= CardGeometry.minWidth && small.height >= CardGeometry.minHeight)
    #expect(abs(small.height / small.width - 0.75) < 0.001)
}

// MARK: Links

@Test("S-018 Nur http, https und mailto werden angenommen",
      arguments: [
        ("https://www.beispiel.de/seite?x=1", true), ("http://localhost:8080", true),
        ("mailto:anna@example.com", true), ("www.beispiel.de", true), ("beispiel.de/pfad", true),
        ("ftp://server.de/datei", false), ("file:///etc/hosts", false), ("javascript:alert(1)", false),
        ("mailto:", false), ("https://", false), ("Hallo Welt", false), ("z.B.", false), ("", false),
        ("data:text/html,hi", false),
      ])
func parseLinks(_ input: String, _ ok: Bool) {
    #expect((LinkAddress.parse(input) != nil) == ok)
}

@Test("S-018 Beim Einsetzen und Ziehen zählen nur vollständige Adressen")
func strictLinks() {
    #expect(LinkAddress.strict("https://example.com") != nil)
    #expect(LinkAddress.strict("www.example.com") == nil)
    #expect(LinkAddress.strict("Termin um 12.30") == nil)
}

@Test("S-018 Ohne eigenen Titel steht die Domain da")
func domains() {
    #expect(LinkAddress.domain(of: "https://www.visitnorway.de/reise") == "visitnorway.de")
    #expect(LinkAddress.domain(of: "http://vy.no") == "vy.no")
    #expect(LinkAddress.domain(of: "mailto:anna@example.com?subject=Hi") == "anna@example.com")
    #expect(LinkAddress.displayTitle(title: "  ", address: "https://www.vy.no") == "vy.no")
    #expect(LinkAddress.displayTitle(title: "Zugtickets", address: "https://www.vy.no") == "Zugtickets")
    #expect(LinkAddress.subtitle(title: "Zugtickets", address: "https://www.vy.no/de/reise") == "vy.no")
    #expect(LinkAddress.subtitle(title: "", address: "https://www.vy.no/de/reise") == "vy.no/de/reise")
    #expect(LinkAddress.subtitle(title: "", address: "https://www.vy.no") == "https://www.vy.no")
}

@Test("S-019 Titel und Adresse einer Linkkarte lassen sich getrennt ändern")
func editLinkSeparately() throws {
    let container = try PinnwerkStore.inMemory()
    let context = ModelContext(container)
    let card = Card(kind: .link, x: 0, y: 0)
    card.linkURL = "https://vy.no"
    context.insert(card)
    card.linkTitle = "Züge"
    #expect(card.linkURL == "https://vy.no")
    card.linkURL = LinkAddress.parse("www.sj.se")!.absoluteString
    #expect(card.linkTitle == "Züge")
    #expect(LinkAddress.displayTitle(title: card.linkTitle, address: card.linkURL) == "Züge")
}

@Test("S-018, S-047 Nur die Linkvorschau darf ins Netz, und nur über LinkPresentation")
func noNetworkCode() throws {
    let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Sources")
    let forbidden = ["URLSession", "URLRequest", "NWConnection", "NWPathMonitor", "import Network", "import WebKit",
                     "WKWebView", "import LinkPresentation", "LPMetadataProvider", "CFStream", "CFHTTP",
                     "NSURLConnection", "contentsOf: URL(string"]
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    #expect(files.count > 10)
    // Phase 10c: Die Linkvorschau (S-047) holt Titel und Bild über LinkPresentation, nur in
    // dieser einen Datei. Alles andere bleibt ohne Netzwerk.
    let previewFile = "LinkPreviewService.swift"
    #expect(files.contains { $0.lastPathComponent == previewFile })
    for file in files {
        let text = try String(contentsOf: file, encoding: .utf8)
        let allowed: Set<String> = file.lastPathComponent == previewFile ? ["import LinkPresentation", "LPMetadataProvider"] : []
        for word in forbidden where !allowed.contains(word) {
            #expect(!text.contains(word), "\(file.lastPathComponent) enthält \(word)")
        }
    }
}
