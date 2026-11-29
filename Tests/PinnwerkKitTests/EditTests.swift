import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PinnwerkKit

// Auswahl, Widerrufen, Kopieren und Duplizieren (S-021 bis S-026).
// Alles in einer Datenbank im Arbeitsspeicher, nie mit echten Daten.

private func setup() throws -> (ModelContext, Board) {
    let context = ModelContext(try PinnwerkStore.inMemory())
    let board = Board(name: "Test", sortIndex: 0)
    context.insert(board)
    return (context, board)
}

private func addCard(_ context: ModelContext, _ board: Board, x: Double, y: Double, text: String = "",
                     kind: CardKind = .text) -> Card {
    let card = Card(kind: kind, x: x, y: y, width: 100, height: 50)
    card.text = text
    context.insert(card)
    card.board = board
    return card
}

private func item(_ card: Card) -> CardGeometry.Item {
    CardGeometry.Item(id: card.uid, rect: CGRect(x: card.x, y: card.y, width: card.width, height: card.height), z: card.zIndex)
}

@Test("S-021 Der Auswahlrahmen erfasst jede Karte, die er berührt")
func marquee() throws {
    let (context, board) = try setup()
    let a = addCard(context, board, x: 0, y: 0)
    let b = addCard(context, board, x: 200, y: 0)
    let c = addCard(context, board, x: 0, y: 200)
    let items = [a, b, c].map(item)
    // Rahmen von rechts unten nach links oben gezogen, streift a und b nur am Rand.
    let hit = CardGeometry.touching(CGRect(x: 250, y: 40, width: -160, height: -60), in: items)
    #expect(hit == [a.uid, b.uid])
    #expect(CardGeometry.touching(CGRect(x: 120, y: 80, width: 40, height: 40), in: items).isEmpty)
}

@Test("S-026 Leserichtung und ⌥-Pfeiltasten finden die nächste Karte")
func keyboardNavigation() throws {
    let (context, board) = try setup()
    let a = addCard(context, board, x: 0, y: 0)
    let b = addCard(context, board, x: 300, y: 10)
    let c = addCard(context, board, x: 10, y: 300)
    let d = addCard(context, board, x: 600, y: 400)
    let items = [d, c, b, a].map(item)
    #expect(CardGeometry.readingOrder(items) == [a.uid, b.uid, c.uid, d.uid])
    #expect(CardGeometry.nearest(from: a.uid, .right, in: items) == b.uid)
    #expect(CardGeometry.nearest(from: a.uid, .down, in: items) == c.uid)
    #expect(CardGeometry.nearest(from: a.uid, .left, in: items) == nil)
    #expect(CardGeometry.nearest(from: b.uid, .left, in: items) == a.uid)
    #expect(CardGeometry.nearest(from: c.uid, .up, in: items) == a.uid)
}

@Test("S-022 Anlegen, Ändern und Löschen lassen sich je als ein Schritt widerrufen und wiederholen")
func undoRedo() throws {
    let (context, board) = try setup()
    let a = addCard(context, board, x: 0, y: 0, text: "Alt")
    let b = addCard(context, board, x: 200, y: 0, text: "B")
    try context.save()

    // Bewegen zweier Karten: ein Schritt
    let before: [UUID: CardSnapshot?] = [a.uid: CardSnapshot(a), b.uid: CardSnapshot(b)]
    a.x += 50; b.x += 50; a.text = "Neu"
    let after: [UUID: CardSnapshot?] = [a.uid: CardSnapshot(a), b.uid: CardSnapshot(b)]
    let step = CardStep(name: "Bewegen", before: before, after: after)
    #expect(!step.isEmpty)
    CardHistory.apply(step.before, in: context)
    #expect(a.x == 0 && b.x == 200 && a.text == "Alt")
    CardHistory.apply(step.after, in: context)
    #expect(a.x == 50 && b.x == 250 && a.text == "Neu")

    // Löschen und widerrufen: gleiche ID, gleiche Werte, wieder auf dem Board
    let snap = CardSnapshot(b)
    context.delete(b)
    try context.save()
    #expect(CardHistory.card(snap.uid, in: context) == nil)
    let boards = CardHistory.apply([snap.uid: snap], in: context)
    let restored = try #require(CardHistory.card(snap.uid, in: context))
    #expect(boards == [board.uid])
    #expect(CardSnapshot(restored) == snap)
    #expect(board.cards.contains { $0.uid == snap.uid })

    // Anlegen widerrufen: Karte verschwindet
    CardHistory.apply([snap.uid: nil], in: context)
    #expect(CardHistory.card(snap.uid, in: context) == nil)
    #expect(CardStep(name: "x", before: [a.uid: CardSnapshot(a)], after: [a.uid: CardSnapshot(a)]).isEmpty)
}

@Test("S-022 Eine gelöschte Bildkarte ist nach dem Widerrufen wieder da, samt Datei")
func undoDeletedImage() throws {
    let (context, board) = try setup()
    let dir = URL(fileURLWithPath: "/tmp/PinnwerkTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let source = dir.appending(path: "a.png")
    try writePNG(source)
    let name = try store.importFile(at: source).fileName
    let card = addCard(context, board, x: 0, y: 0, kind: .image)
    card.imageFile = name
    let snap = CardSnapshot(card)
    context.delete(card)
    try context.save()
    // Solange widerrufen werden kann, zeigt eine Karte im Verlauf auf die Datei: Sie bleibt.
    #expect(store.exists(name))
    CardHistory.apply([snap.uid: snap], in: context)
    #expect(CardHistory.card(snap.uid, in: context)?.imageFile == name)
}

@Test("S-023 Eingesetzte Karten bekommen neue IDs und behalten ihre Abstände")
func pastePlacement() throws {
    let (context, board) = try setup()
    let other = Board(name: "Anderes", sortIndex: 1)
    context.insert(other)
    let a = addCard(context, board, x: 0, y: 0, text: "A")
    let b = addCard(context, board, x: 300, y: 100, text: "B")
    let payload = CardClipboard.Payload(cards: [CardSnapshot(a), CardSnapshot(b)], imagePaths: [:])
    let data = try #require(CardClipboard.encode(payload))
    let decoded = try #require(CardClipboard.decode(data))
    #expect(decoded == payload)
    let placed = CardClipboard.placed(decoded.cards, centeredAt: CGPoint(x: 1000, y: 1000), boardUID: other.uid, frontZ: 7)
    #expect(Set(placed.map(\.uid)).isDisjoint(with: [a.uid, b.uid]))
    #expect(placed.allSatisfy { $0.boardUID == other.uid })
    let bounds = try #require(CardClipboard.union(placed))
    #expect(bounds.midX == 1000 && bounds.midY == 1000)
    #expect(placed[1].x - placed[0].x == 300 && placed[1].y - placed[0].y == 100)
    #expect(placed.map(\.zIndex) == [7, 8])
    CardHistory.apply(Dictionary(uniqueKeysWithValues: placed.map { ($0.uid, Optional($0)) }), in: context)
    #expect(other.cards.count == 2 && board.cards.count == 2)
}

@Test("S-023 Kopierter Text landet zusätzlich als reiner Text in der Zwischenablage")
func plainText() throws {
    let (context, board) = try setup()
    let a = addCard(context, board, x: 0, y: 100, text: "Zweite Zeile")
    let b = addCard(context, board, x: 0, y: 0, text: "Erste")
    let link = addCard(context, board, x: 0, y: 200, kind: .link)
    link.linkURL = "https://vy.no"
    link.linkTitle = "Züge"
    let image = addCard(context, board, x: 0, y: 300, kind: .image)
    image.text = "foto.jpg"
    let text = CardClipboard.plainText([a, b, link, image].map(CardSnapshot.init))
    #expect(text == "Erste\n\nZweite Zeile\n\nZüge\nhttps://vy.no")
}

@Test("S-024 Kopien liegen 20 Punkte versetzt, vor allen anderen")
func duplicate() throws {
    let (context, board) = try setup()
    let a = addCard(context, board, x: 10, y: 10, text: "A")
    let copies = CardClipboard.duplicated([CardSnapshot(a)], boardUID: board.uid, frontZ: 5)
    #expect(copies.count == 1 && copies[0].uid != a.uid)
    #expect(copies[0].x == 30 && copies[0].y == 30 && copies[0].zIndex == 5 && copies[0].text == "A")
}

@Test("S-023 Bilder werden beim Einsetzen als eigene Dateien kopiert")
func duplicateImageFile() throws {
    let dir = URL(fileURLWithPath: "/tmp/PinnwerkTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = ImageStore(directory: dir.appending(path: "Images"))
    let source = dir.appending(path: "a.png")
    try writePNG(source)
    let first = try store.importFile(at: source).fileName
    let copy = try store.duplicate(store.fileURL(first))
    #expect(copy != first && store.exists(copy) && store.exists(first))
    #expect(FileManager.default.fileExists(atPath: store.thumbURL(copy).path))
    #expect(throws: ImageStore.ImportError.notAnImage) { try store.duplicate(dir.appending(path: "fehlt.png")) }
}

private func writePNG(_ url: URL) throws {
    let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    #expect(CGImageDestinationFinalize(dest))
}
