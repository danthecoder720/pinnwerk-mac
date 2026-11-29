import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Phase 10b (Stifte). Alle Datenbanken liegen im Arbeitsspeicher oder in einem eigenen
// Ordner unter /tmp, nie bei den echten Daten.

@MainActor
@Test("Eine Datenbank aus Schema 3 geht mit Schema 4 ohne Verlust auf")
func migratesV3Store() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-Migration4-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), noteID = UUID(), otherID = UUID(), arrowID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV3.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV3.Board(name: "Wochenende", sortIndex: 1)
        board.uid = boardID
        board.color = "coral"
        board.symbol = "heart"
        context.insert(board)
        let note = SchemaV3.Card(kind: .text, x: 0, y: 0, width: 180, height: 160)
        note.uid = noteID
        note.text = "Zelt"
        note.color = "sand"
        note.locked = true
        let other = SchemaV3.Card(kind: .text, x: 400, y: 0)
        other.uid = otherID
        let arrow = SchemaV3.Card(kind: .arrow, x: 0, y: 0)
        arrow.uid = arrowID
        arrow.fromCard = noteID
        arrow.toCard = otherID
        arrow.color = "sky"
        for card in [note, other, arrow] {
            context.insert(card)
            card.board = board
        }
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let board = try #require(try context.fetch(FetchDescriptor<Board>()).first)
    #expect(board.uid == boardID && board.name == "Wochenende" && board.color == "coral" && board.symbol == "heart")
    #expect(board.cards.count == 3)
    let note = try #require(board.cards.first { $0.uid == noteID })
    #expect(note.text == "Zelt" && note.color == "sand" && note.locked && note.width == 180)
    let arrow = try #require(board.cards.first { $0.uid == arrowID })
    #expect(arrow.kind == .arrow && arrow.fromCard == noteID && arrow.toCard == otherID && arrow.color == "sky")
    #expect(board.cards.allSatisfy { $0.pen == "" && $0.ink.isEmpty })
    // Weiterarbeiten: einen Strich speichern.
    let (rect, ink) = try #require(StrokeGeometry.make(points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40)], pen: .marker))
    let stroke = Card(kind: .stroke, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    stroke.pen = Pen.marker.rawValue
    stroke.ink = ink
    context.insert(stroke)
    stroke.board = board
    try context.save()
    #expect(BoardTree.cardCount(of: board) == 2)
}

@Test("Punkte gehen über Daten hin und zurück")
func encodesPoints() {
    let points = [CGPoint(x: 0, y: 0), CGPoint(x: 0.25, y: 1), CGPoint(x: 1, y: 0.5)]
    let data = StrokeGeometry.encode(points)
    #expect(data.count == 24)
    #expect(StrokeGeometry.decode(data) == points)
    #expect(StrokeGeometry.decode(Data()).isEmpty)
    #expect(StrokeGeometry.decode(Data([1, 2, 3])).isEmpty)
}

@Test("Ein Strich liegt in seiner Karte und streckt sich mit ihr")
func strokeRect() throws {
    let points = [CGPoint(x: 100, y: 200), CGPoint(x: 150, y: 260), CGPoint(x: 300, y: 220)]
    let (rect, ink) = try #require(StrokeGeometry.make(points: points, pen: .marker))
    let pad = StrokeGeometry.padding(for: .marker)
    #expect(rect == CGRect(x: 100 - pad, y: 200 - pad, width: 200 + 2 * pad, height: 60 + 2 * pad))
    let back = StrokeGeometry.points(StrokeGeometry.decode(ink), in: rect, pen: .marker)
    for (a, b) in zip(back, points) { #expect(abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01) }
    // Verschoben: gleiche Form, anderer Ort.
    let moved = StrokeGeometry.points(StrokeGeometry.decode(ink), in: rect.offsetBy(dx: 50, dy: -20), pen: .marker)
    #expect(abs(moved[2].x - 350) < 0.01 && abs(moved[2].y - 200) < 0.01)
    // Doppelt so breit: der letzte Punkt rückt nach rechts.
    let wide = CGRect(x: rect.minX, y: rect.minY, width: 400 + 2 * pad, height: rect.height)
    let stretched = StrokeGeometry.points(StrokeGeometry.decode(ink), in: wide, pen: .marker)
    #expect(abs(stretched[2].x - 500) < 0.01)
    // Eine waagerechte Linie und ein Tupfer bekommen trotzdem eine Fläche.
    let flat = try #require(StrokeGeometry.make(points: [CGPoint(x: 0, y: 5), CGPoint(x: 80, y: 5)], pen: .fineliner))
    #expect(flat.rect.height > 0 && flat.rect.width > 80)
    let dot = try #require(StrokeGeometry.make(points: [CGPoint(x: 7, y: 7)], pen: .highlighter))
    #expect(dot.rect.midX == 7 && dot.rect.midY == 7)
    #expect(StrokeGeometry.make(points: [], pen: .marker) == nil)
}

@Test("Vereinfachen behält Ecken und lässt Punkte auf einer Geraden weg")
func simplifiesStroke() {
    let line = (0...20).map { CGPoint(x: CGFloat($0) * 5, y: 0) }
    #expect(StrokeGeometry.simplified(line, tolerance: 0.5) == [line[0], line[20]])
    let corner = line + (1...10).map { CGPoint(x: 100, y: CGFloat($0) * 5) }
    let simple = StrokeGeometry.simplified(corner, tolerance: 0.5)
    #expect(simple.count == 3 && simple[1] == CGPoint(x: 100, y: 0))
    #expect(StrokeGeometry.path(through: simple).boundingBoxOfPath.width >= 99)
    #expect(!StrokeGeometry.path(through: [CGPoint(x: 3, y: 3)]).isEmpty)
}

@Test("Anklicken und Radieren treffen den Strich, nicht die leere Fläche daneben")
func strokeHits() {
    let points = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)]
    #expect(StrokeGeometry.distance(from: CGPoint(x: 50, y: 4), toPolyline: points) == 4)
    #expect(StrokeGeometry.distance(from: CGPoint(x: 50, y: 50), toPolyline: points) == 50)
    // Schneller Radierer quer über die Linie: kein Zwischenpunkt liegt nah, die Strecke schon.
    #expect(StrokeGeometry.touches(points, from: CGPoint(x: 50, y: -60), to: CGPoint(x: 50, y: 60), radius: 4))
    #expect(!StrokeGeometry.touches(points, from: CGPoint(x: 20, y: 20), to: CGPoint(x: 80, y: 60), radius: 4))
}

@MainActor
@Test("Striche kommen mit Stift und Punkten durch Kopieren, Snapshot und Sicherung")
func strokesSurviveCopies() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Skizzen", sortIndex: 0)
    context.insert(board)
    let (rect, ink) = try #require(StrokeGeometry.make(points: [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 30)], pen: .highlighter))
    let stroke = Card(kind: .stroke, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    (stroke.pen, stroke.ink, stroke.color) = (Pen.highlighter.rawValue, ink, CardColor.sand.rawValue)
    context.insert(stroke)
    stroke.board = board
    try context.save()
    let copy = try #require(CardClipboard.duplicated([CardSnapshot(stroke)], boardUID: board.uid, frontZ: 3).first)
    #expect(copy.uid != stroke.uid && copy.pen == "highlighter" && copy.ink == ink && copy.color == "sand")
    #expect(CardClipboard.plainText([CardSnapshot(stroke)]).isEmpty)
    let json = try JSONEncoder().encode(CardSnapshot(stroke))
    #expect(try JSONDecoder().decode(CardSnapshot.self, from: json) == CardSnapshot(stroke))
    let manifest = try JSONDecoder().decode(Backup.Manifest.self, from: JSONEncoder().encode(Backup.manifest(from: context)))
    #expect(manifest.version == Backup.formatVersion)
    let result = try Backup.apply(manifest, imageMapping: [:], mode: .add, in: context)
    let restored = try #require(CardHistory.board(result.boardIDs[0], in: context)?.cards.first)
    #expect(restored.kind == .stroke && restored.pen == "highlighter" && restored.ink == ink && restored.color == "sand")
    #expect(Pen.named("gibtsnicht") == .fineliner && Pen.allCases.count == 3)
}
