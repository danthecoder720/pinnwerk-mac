import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PinnwerkKit

// Tests für die Sicherung (S-027, S-028). Jede Datenbank liegt nur im Arbeitsspeicher,
// jede Datei in einem eigenen Ordner unter /tmp. Die echten Daten werden nie berührt.

private func tempDir() throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/PinnwerkBackupTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func pngData(width: Int, height: Int, red: Double) -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: red, green: 0.5, blue: 0.3, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

/// Zwei Boards mit Text-, Link- und Bildkarten, eine Bildkarte ohne Datei.
@MainActor
private func makeSample(in context: ModelContext, images: ImageStore) throws -> (photo: String, missing: String) {
    let travel = Board(name: "Reiseideen 🇳🇴", sortIndex: 0)
    travel.viewportX = 120; travel.viewportY = -40; travel.zoom = 0.75
    let garden = Board(name: "Gartenhaus", sortIndex: 1)
    context.insert(travel); context.insert(garden)
    let note = Card(kind: .text, x: 10, y: 20, width: 220, height: 96)
    note.text = "Hütte am See\nAnzahlung bis Freitag ✅"
    note.zIndex = 3
    let link = Card(kind: .link, x: 300, y: 20, width: 240, height: 64)
    link.linkURL = "https://www.vy.no/de"; link.linkTitle = "Zugverbindung"
    let photo = try images.importData(pngData(width: 640, height: 480, red: 0.8))
    let image = Card(kind: .image, x: -50, y: 400, width: 400, height: 300)
    image.imageFile = photo.fileName; image.text = "Holzhaus.png"
    let lost = Card(kind: .image, x: 600, y: 400, width: 300, height: 200)
    lost.imageFile = "\(UUID().uuidString).jpeg"; lost.text = "Pergola.jpeg"
    for (card, board) in [(note, travel), (link, travel), (image, garden), (lost, garden)] {
        context.insert(card)
        card.board = board
    }
    try context.save()
    return (photo.fileName, lost.imageFile)
}

/// Der Inhalt ohne das, was sich beim Einlesen ändern darf (Bilddateinamen, Zeitpunkt der Sicherung).
private func comparable(_ manifest: Backup.Manifest) -> [Backup.BoardRecord] {
    manifest.boards.map { board in
        var b = board
        b.cards = b.cards.map { var c = $0; c.imageFile = c.kind == .image ? "-" : c.imageFile; c.boardUID = nil; return c }
        return b
    }
}

@MainActor
@Test("S-027 Die Datei enthält boards.json mit Formatversion und alle vorhandenen Bilder")
func backupContents() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let context = ModelContext(try PinnwerkStore.inMemory())
    let sample = try makeSample(in: context, images: images)
    let file = dir.appending(path: Backup.suggestedName(for: Date(timeIntervalSince1970: 1_795_953_600),
                                                         timeZone: TimeZone(identifier: "Europe/Berlin")!))
    #expect(file.lastPathComponent == "Pinnwerk-Sicherung 2026-11-29.pinnwerk-backup")
    try Backup.write(try Backup.manifest(from: context), images: images, to: file)

    let opened = try Backup.open(file)
    defer { opened.discard() }
    let json = try String(contentsOf: opened.folder.appending(path: "boards.json"), encoding: .utf8)
    #expect(json.contains("\"format\" : \"pinnwerk-backup\""))
    #expect(json.contains("\"version\" : \(Backup.formatVersion)"))
    #expect(opened.manifest.boards.count == 2 && opened.manifest.cardCount == 4)
    #expect(opened.availableImages == [sample.photo])
    let copied = try Data(contentsOf: opened.folder.appending(path: "Images/\(sample.photo)"))
    #expect(copied == (try Data(contentsOf: images.fileURL(sample.photo))))
    // Keine halbfertige Datei bleibt neben der Sicherung liegen.
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".teil") }.isEmpty)
}

@MainActor
@Test("S-027 Export und Import in eine leere Testdatenbank ergeben dieselben Daten")
func roundTrip() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let context = ModelContext(try PinnwerkStore.inMemory())
    let sample = try makeSample(in: context, images: images)
    let file = dir.appending(path: "a.pinnwerk-backup")
    let before = try Backup.manifest(from: context)
    try Backup.write(before, images: images, to: file)

    let otherImages = ImageStore(directory: dir.appending(path: "Andere-Images"))
    let empty = ModelContext(try PinnwerkStore.inMemory())
    let opened = try Backup.open(file)
    defer { opened.discard() }
    let mapping = try Backup.copyImages(of: opened, into: otherImages)
    let result = try Backup.apply(opened.manifest, imageMapping: mapping, mode: .replace, in: empty)
    #expect(result.boards == 2 && result.cards == 4)
    let after = try Backup.manifest(from: empty)
    let a = comparable(after), b = comparable(before)
    #expect(a.count == b.count)
    for (x, y) in zip(a, b) {
        var xb = x, yb = y
        xb.cards = []; yb.cards = []
        #expect(xb == yb, "Board \(y.name)")
        #expect(x.cards.count == y.cards.count)
        for (c, d) in zip(x.cards, y.cards) { #expect(c == d, "Karte \(d.text): \(c) ≠ \(d)") }
    }
    // Das Bild ist als eigene Datei da und Pixel für Pixel gleich.
    let imported = try #require(mapping[sample.photo])
    #expect(imported != sample.photo)
    #expect(try Data(contentsOf: otherImages.fileURL(imported)) == (try Data(contentsOf: images.fileURL(sample.photo))))
    let cards = try empty.fetch(FetchDescriptor<Card>())
    #expect(cards.contains { $0.imageFile == imported })
    // Das fehlende Bild bleibt eine Karte mit „Bild fehlt“.
    #expect(cards.contains { $0.imageFile == sample.missing && !otherImages.exists(sample.missing) })
}

@MainActor
@Test("S-028 Hinzufügen: neue IDs, hinten angehängt, Vorhandenes bleibt")
func addMode() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let context = ModelContext(try PinnwerkStore.inMemory())
    _ = try makeSample(in: context, images: images)
    let file = dir.appending(path: "a.pinnwerk-backup")
    try Backup.write(try Backup.manifest(from: context), images: images, to: file)
    let oldBoards = Set(try context.fetch(FetchDescriptor<Board>()).map(\.uid))
    let oldCards = Set(try context.fetch(FetchDescriptor<Card>()).map(\.uid))

    let opened = try Backup.open(file)
    defer { opened.discard() }
    let result = try Backup.apply(opened.manifest, imageMapping: try Backup.copyImages(of: opened, into: images),
                                  mode: .add, in: context)
    let boards = try context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))
    #expect(boards.map(\.name) == ["Reiseideen 🇳🇴", "Gartenhaus", "Reiseideen 🇳🇴", "Gartenhaus"])
    #expect(Set(result.boardIDs).isDisjoint(with: oldBoards))
    let cards = try context.fetch(FetchDescriptor<Card>())
    #expect(cards.count == 8 && Set(cards.map(\.uid)).count == 8 && oldCards.isSubset(of: Set(cards.map(\.uid))))
    #expect(boards.prefix(2).allSatisfy { oldBoards.contains($0.uid) && $0.cards.count == 2 })
}

@MainActor
@Test("S-028 Ersetzen: vorher vorhandene Boards sind weg, die IDs der Sicherung bleiben")
func replaceMode() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let source = ModelContext(try PinnwerkStore.inMemory())
    _ = try makeSample(in: source, images: images)
    let file = dir.appending(path: "a.pinnwerk-backup")
    let manifest = try Backup.manifest(from: source)
    try Backup.write(manifest, images: images, to: file)

    let target = ModelContext(try PinnwerkStore.inMemory())
    target.insert(Board(name: "Alt", sortIndex: 0))
    try target.save()
    let opened = try Backup.open(file)
    defer { opened.discard() }
    try Backup.apply(opened.manifest, imageMapping: [:], mode: .replace, in: target)
    let boards = try target.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))
    #expect(boards.map(\.name) == ["Reiseideen 🇳🇴", "Gartenhaus"])
    #expect(boards.map(\.uid) == manifest.boards.map(\.uid))
    #expect(try target.fetch(FetchDescriptor<Card>()).count == 4)
}

@Test("S-028 Kaputte oder fremde Dateien werden abgelehnt", arguments: ["zufall", "text", "zip", "ohne-json", "fremd", "symlink"])
func rejectsBadFiles(_ kind: String) throws {
    let dir = try tempDir()
    let file = dir.appending(path: "x.pinnwerk-backup")
    let folder = dir.appending(path: "inhalt", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
    switch kind {
    case "zufall": try Data((0..<4096).map { _ in UInt8.random(in: 0...255) }).write(to: file)
    case "text": try "Hallo".write(to: file, atomically: true, encoding: .utf8)
    case "zip": try Data([0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0, count: 200)).write(to: file)
    case "ohne-json":
        try Data("x".utf8).write(to: folder.appending(path: "Images/notiz.txt"))
        try Backup.archive(folder, to: file)
    case "fremd":
        try Data(#"{"format":"anders","version":1,"boards":[]}"#.utf8).write(to: folder.appending(path: "boards.json"))
        try Backup.archive(folder, to: file)
    default:
        try Data(#"{"format":"pinnwerk-backup","version":1,"createdAt":817646400,"boards":[]}"#.utf8)
            .write(to: folder.appending(path: "boards.json"))
        try FileManager.default.createSymbolicLink(atPath: folder.appending(path: "Images/geheim").path,
                                                   withDestinationPath: "/etc/hosts")
        try Backup.archive(folder, to: file)
    }
    #expect(throws: Backup.BackupError.notABackup) { try Backup.open(file) }
}

@Test("S-028 Eine Sicherung aus einer neueren Version wird als solche gemeldet")
func newerVersion() throws {
    let dir = try tempDir()
    let folder = dir.appending(path: "inhalt", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(#"{"format":"pinnwerk-backup","version":99,"boards":[]}"#.utf8).write(to: folder.appending(path: "boards.json"))
    let file = dir.appending(path: "neu.pinnwerk-backup")
    try Backup.archive(folder, to: file)
    #expect(throws: Backup.BackupError.newerVersion(99)) { try Backup.open(file) }
}

@MainActor
@Test("S-028 Abbrechen beim Kopieren der Bilder lässt keine Dateien zurück")
func cancelCopy() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let context = ModelContext(try PinnwerkStore.inMemory())
    let garden = Board(name: "Viele Bilder", sortIndex: 0)
    context.insert(garden)
    for i in 0..<5 {
        let card = Card(kind: .image, x: Double(i) * 50, y: 0)
        card.imageFile = try images.importData(pngData(width: 64, height: 64, red: Double(i) / 5)).fileName
        context.insert(card)
        card.board = garden
    }
    let file = dir.appending(path: "a.pinnwerk-backup")
    try Backup.write(try Backup.manifest(from: context), images: images, to: file)
    let opened = try Backup.open(file)
    defer { opened.discard() }
    let target = ImageStore(directory: dir.appending(path: "Ziel"))
    let counter = Counter()
    #expect(throws: Backup.BackupError.cancelled) {
        _ = try Backup.copyImages(of: opened, into: target, progress: { done, _ in counter.set(done) },
                                  isCancelled: { counter.value >= 3 })
    }
    let left = (try? FileManager.default.contentsOfDirectory(atPath: target.directory.path))?
        .filter { ImageStore.isOwnFileName($0) } ?? []
    #expect(left.isEmpty)
}

private final class Counter: @unchecked Sendable {
    // Nur aus einem Thread benutzt (der Test ruft copyImages synchron auf).
    private(set) var value = 0
    func set(_ v: Int) { value = v }
}

@MainActor
@Test("S-027 Messung: Sicherung mit 500 Karten und 100 Fotos (1600 × 1200)",
      .enabled(if: ProcessInfo.processInfo.environment["PINNWERK_MESSUNG"] == "1", "dauert gut eine Minute"))
func backupTiming() throws {
    let dir = try tempDir()
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let context = ModelContext(try PinnwerkStore.inMemory())
    let board = Board(name: "Groß", sortIndex: 0)
    context.insert(board)
    // Rauschen statt Farbfläche: so groß wie ein echtes Foto (etwa 1–2 MB als JPEG).
    func photo() -> Data {
        let w = 1600, h = 1200
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = .random(in: 0...255); bytes[i + 1] = .random(in: 0...255); bytes[i + 2] = .random(in: 0...255)
        }
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return data as Data
    }
    for i in 0..<500 {
        let card = Card(kind: i % 5 == 0 ? .image : .text, x: Double(i % 25) * 240, y: Double(i / 25) * 160)
        if card.kind == .image { card.imageFile = try images.importData(photo()).fileName } else { card.text = "Karte \(i)" }
        context.insert(card)
        card.board = board
    }
    try context.save()
    let file = dir.appending(path: "gross.pinnwerk-backup")
    var start = Date.now
    try Backup.write(try Backup.manifest(from: context), images: images, to: file)
    let exportTime = Date.now.timeIntervalSince(start)
    start = Date.now
    let opened = try Backup.open(file)
    defer { opened.discard() }
    let mapping = try Backup.copyImages(of: opened, into: ImageStore(directory: dir.appending(path: "Ziel")))
    try Backup.apply(opened.manifest, imageMapping: mapping, mode: .replace, in: ModelContext(try PinnwerkStore.inMemory()))
    let importTime = Date.now.timeIntervalSince(start)
    let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0) / 1_000_000
    print("MESSUNG Sicherung: Export \(String(format: "%.2f", exportTime)) s, Import \(String(format: "%.2f", importTime)) s, Datei \(size) MB")
    #expect(mapping.count == 100)
    #expect(exportTime < 30 && importTime < 60)
}
