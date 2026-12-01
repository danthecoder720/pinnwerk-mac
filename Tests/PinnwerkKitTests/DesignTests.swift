import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PinnwerkKit

// Gestalten (S-058 bis S-061): Hintergründe, Sticker, Formen, Schriftarten.
// Datenbanken nur im Arbeitsspeicher oder in einem eigenen Ordner unter /tmp.

private func tempDir(_ name: String) throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/PinnwerkDesignTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func pngData() -> Data {
    let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

@MainActor
@Test("Eine Datenbank aus Schema 7 geht mit Schema 8 ohne Verlust auf, neue Felder sind leer")
func migratesV7Store() throws {
    let dir = try tempDir("Migration8")
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), cardID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV7.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV7.Board(name: "Garten", sortIndex: 0)
        board.uid = boardID
        board.color = "sage"
        context.insert(board)
        let note = SchemaV7.Card(kind: .text, x: 4, y: 8, width: 240, height: 80)
        note.uid = cardID
        note.text = "Beet umgraben"
        note.color = "sand"
        context.insert(note)
        note.board = board
        let item = SchemaV7.TrashItem()
        item.title = "Alt"; item.originBoard = boardID; item.cardCount = 1
        context.insert(item)
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let board = try #require(try context.fetch(FetchDescriptor<Board>()).first)
    let note = try #require(board.cards.first { $0.uid == cardID })
    #expect(board.uid == boardID && board.color == "sage" && note.text == "Beet umgraben" && note.color == "sand")
    #expect(board.background.isEmpty && board.backgroundColor.isEmpty && board.backgroundImage.isEmpty)
    #expect(note.font.isEmpty && note.shape.isEmpty)
    #expect(try context.fetch(FetchDescriptor<TrashItem>()).count == 1)
    // Die neuen Felder lassen sich setzen und bleiben nach erneutem Öffnen erhalten.
    board.background = BoardPattern.grid.rawValue
    board.backgroundColor = "sky"
    note.font = CardFont.hand.rawValue
    try context.save()
    let reopenedContainer = try PinnwerkStore.container(at: url)
    let reopened = try #require(try reopenedContainer.mainContext.fetch(FetchDescriptor<Board>()).first)
    #expect(reopened.background == "grid" && reopened.backgroundColor == "sky")
    #expect(reopened.cards.first?.font == "hand")
}

@MainActor
@Test("Sicherung: Hintergrund, Hintergrundbild, Schrift, Form und Sticker kommen zurück")
func backupRoundTripDesign() throws {
    let dir = try tempDir("Backup")
    defer { try? FileManager.default.removeItem(at: dir) }
    let images = ImageStore(directory: dir.appending(path: "Images"))
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Moodboard", sortIndex: 0)
    board.background = "lines"; board.backgroundColor = "rose"
    let picture = try images.importData(pngData())
    board.backgroundImage = picture.fileName
    context.insert(board)
    let text = Card(kind: .text, x: 0, y: 0); text.text = "Handschrift"; text.font = "hand"
    let shape = Card(kind: .shape, x: 300, y: 0, width: 220, height: 140); shape.shape = "cloud"; shape.text = "Idee"; shape.font = "serif"
    let sticker = Card(kind: .sticker, x: 600, y: 0, width: 96, height: 96); sticker.text = "🚀"
    for c in [text, shape, sticker] { context.insert(c); c.board = board }
    try context.save()

    let before = try Backup.manifest(from: context)
    #expect(before.imageFiles.contains(picture.fileName))
    let file = dir.appending(path: "a.pinnwerk-backup")
    try Backup.write(before, images: images, to: file)

    let otherImages = ImageStore(directory: dir.appending(path: "Andere"))
    let otherContainer = try PinnwerkStore.inMemory()
    let empty = otherContainer.mainContext
    let opened = try Backup.open(file)
    defer { opened.discard() }
    let mapping = try Backup.copyImages(of: opened, into: otherImages)
    _ = try Backup.apply(opened.manifest, imageMapping: mapping, mode: .replace, in: empty)
    let restored = try #require(try empty.fetch(FetchDescriptor<Board>()).first)
    #expect(restored.background == "lines" && restored.backgroundColor == "rose")
    let newImage = try #require(mapping[picture.fileName])
    #expect(restored.backgroundImage == newImage && otherImages.exists(newImage))
    let cards = restored.cards
    #expect(cards.contains { $0.kind == .text && $0.font == "hand" })
    #expect(cards.contains { $0.kind == .shape && $0.shape == "cloud" && $0.text == "Idee" && $0.font == "serif" })
    #expect(cards.contains { $0.kind == .sticker && $0.text == "🚀" })
}

@MainActor
@Test("Fehlt das Hintergrundbild in der Sicherung, bleibt der Hintergrund ohne Bild")
func backupMissingBackgroundImage() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Ohne Bild", sortIndex: 0)
    board.background = "plain"; board.backgroundImage = "\(UUID().uuidString).png"
    context.insert(board)
    try context.save()
    let manifest = try Backup.manifest(from: context)
    let otherContainer = try PinnwerkStore.inMemory()
    let other = otherContainer.mainContext
    _ = try Backup.apply(manifest, imageMapping: [:], mode: .replace, in: other)
    let restored = try #require(try other.fetch(FetchDescriptor<Board>()).first)
    #expect(restored.background == "plain" && restored.backgroundImage.isEmpty)
}

@MainActor
@Test("Papierkorb: ein gelöschtes Board behält Hintergrund und Bild")
func trashKeepsBackground() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Urlaub", sortIndex: 0)
    board.background = "grid"; board.backgroundColor = "sky"; board.backgroundImage = "strand.jpeg"
    context.insert(board)
    try context.save()
    _ = Trash.add(board: board, in: context)
    #expect(Trash.referencedFiles(in: context).images.contains("strand.jpeg"))
    context.delete(board)
    try context.save()
    let item = try #require(Trash.items(in: context).first)
    let restored = try #require(Trash.restore(item, in: context))
    let back = try #require(try context.fetch(FetchDescriptor<Board>()).first { $0.uid == restored.boardUID })
    #expect(back.background == "grid" && back.backgroundColor == "sky" && back.backgroundImage == "strand.jpeg")
}

@Test("Muster, Schrift und Form: leer gespeichert heißt Standard, Unbekanntes fällt zurück")
func designDefaults() {
    #expect(BoardPattern.named("") == .dots && BoardPattern.named("zickzack") == .dots && BoardPattern.named("grid") == .grid)
    #expect(CardFont.named("") == .system && CardFont.named("mono") == .mono && CardFont.named("comic") == .system)
    #expect(ShapeKind.named("") == .rectangle && ShapeKind.named("bubble") == .bubble)
    #expect(CardFont.applies(to: .shape) && CardFont.applies(to: .text) && !CardFont.applies(to: .image) && !CardFont.applies(to: .sticker))
}

@Test("Formen: Umriss liegt in der Karte, Text liegt im Umriss", arguments: ShapeKind.allCases)
func shapeGeometry(_ shape: ShapeKind) {
    let size = shape.defaultSize
    let rect = CGRect(origin: .zero, size: size)
    let path = ShapeGeometry.path(shape, in: rect)
    #expect(!path.isEmpty)
    #expect(rect.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingBoxOfPath))
    let text = ShapeGeometry.textRect(shape, size: size)
    #expect(text.width > 40 && text.height > 20)
    // Die Ecken und die Mitte des Textbereichs liegen in der Form.
    let inset = text.insetBy(dx: 2, dy: 2)
    for p in [CGPoint(x: inset.midX, y: inset.midY), CGPoint(x: inset.minX, y: inset.minY), CGPoint(x: inset.maxX, y: inset.minY),
              CGPoint(x: inset.minX, y: inset.maxY), CGPoint(x: inset.maxX, y: inset.maxY)] {
        #expect(path.contains(p), "\(shape) \(p)")
    }
}

@Test("Sticker: nur ein Emoji, auch aus mehreren Zeichen; leer wird Stern")
func stickerClean() {
    #expect(StickerSet.clean("  🚀 Rakete") == "🚀")
    #expect(StickerSet.clean("👨‍👩‍👧") == "👨‍👩‍👧")
    #expect(StickerSet.clean("🇳🇴🇩🇪") == "🇳🇴")
    #expect(StickerSet.clean("   \n") == StickerSet.standard)
    #expect(Set(StickerSet.all).count == StickerSet.all.count)
}

@MainActor
@Test("Papierkorb: eine noch nicht gespeicherte Karte, die gleich gelöscht wird, liegt im Papierkorb")
func trashUnsavedCard() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Neu", sortIndex: 0)
    context.insert(board)
    try context.save()
    let sticker = Card(kind: .sticker, x: 0, y: 0, width: 96, height: 96)
    sticker.text = "🚀"
    context.insert(sticker)
    sticker.board = board
    Trash.add(cards: [sticker], from: board, in: context)
    context.delete(sticker)
    let items = Trash.items(in: context)
    let stored = try context.fetch(FetchDescriptor<TrashItem>()).count
    let cardsLeft = try context.fetch(FetchDescriptor<Card>()).map { "\($0.uid == sticker.uid) \($0.isDeleted)" }
    #expect(items.count == 1 && items.first?.title == "🚀", "\(items.map(\.title)) gespeichert=\(stored) karten=\(cardsLeft)")
}
