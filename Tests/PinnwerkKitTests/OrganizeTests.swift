import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Phase 9 (Ordnen). Alle Datenbanken liegen im Arbeitsspeicher oder in einem eigenen
// Ordner unter /tmp, nie bei den echten Daten.

private func tempStoreURL() -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-Migration-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appending(path: "Test.store")
}

@MainActor
@Test("Eine Datenbank aus Schema 1 geht mit Schema 2 ohne Verlust auf")
func migratesV1Store() throws {
    let url = tempStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let boardID = UUID(), cardIDs = (0..<3).map { _ in UUID() }
    let created = Date(timeIntervalSinceReferenceDate: 812_345_678.123456)
    do {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV1.Board(name: "Reiseideen", sortIndex: 3)
        board.uid = boardID
        board.viewportX = 12.5
        board.zoom = 0.75
        board.createdAt = created
        context.insert(board)
        for (i, id) in cardIDs.enumerated() {
            let card = SchemaV1.Card(kind: [.text, .image, .link][i], x: Double(i) * 30.25, y: -7, width: 211, height: 99)
            card.uid = id
            card.text = "Karte \(i) – äöü"
            card.linkURL = i == 2 ? "https://example.org" : ""
            card.imageFile = i == 1 ? "abc.jpg" : ""
            card.zIndex = i
            card.createdAt = created
            context.insert(card)
            card.board = board
        }
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let boards = try context.fetch(FetchDescriptor<Board>())
    #expect(boards.count == 1)
    let board = try #require(boards.first)
    #expect(board.uid == boardID && board.name == "Reiseideen" && board.sortIndex == 3)
    #expect(board.viewportX == 12.5 && board.zoom == 0.75 && board.createdAt == created)
    #expect(board.isNested == false)
    let cards = board.cards.sorted { $0.zIndex < $1.zIndex }
    #expect(cards.map(\.uid) == cardIDs)
    #expect(cards.map(\.kind) == [.text, .image, .link])
    #expect(cards.map(\.text) == ["Karte 0 – äöü", "Karte 1 – äöü", "Karte 2 – äöü"])
    #expect(cards[1].imageFile == "abc.jpg" && cards[2].linkURL == "https://example.org")
    #expect(cards.map(\.x) == [0, 30.25, 60.5] && cards.allSatisfy { $0.width == 211 && $0.height == 99 && $0.y == -7 })
    #expect(cards.allSatisfy { $0.refBoard == nil && $0.columnUID == nil && !$0.inInbox && !$0.locked && $0.order == 0 })
    // Nach dem Öffnen lässt sich wie gewohnt weiterarbeiten.
    cards[0].locked = true
    try context.save()
}

@Test("Spalte: Karten untereinander, gleich breit, Spalte wächst mit")
func columnLayout() throws {
    let a = UUID(), b = UUID(), c = UUID()
    let column = CGRect(x: 100, y: 50, width: 260, height: 10)
    let result = ColumnLayout.layout(column: column, members: [
        .init(id: a, height: 60), .init(id: b, height: 20), .init(id: c, height: 999, aspect: 0.5),
    ])
    let w = 260 - 2 * ColumnLayout.padding
    #expect(result.rects[a] == CGRect(x: 110, y: 50 + ColumnLayout.headerHeight, width: w, height: 60))
    // Mindesthöhe gilt, Bildkarten behalten ihr Seitenverhältnis.
    let ra = try #require(result.rects[a]), rb = try #require(result.rects[b]), rc = try #require(result.rects[c])
    #expect(Double(rb.height) == CardGeometry.minHeight)
    #expect(Double(rb.minY) == Double(ra.maxY) + ColumnLayout.gap)
    #expect(Double(rc.height) == w * 0.5)
    #expect(result.height == Double(rc.maxY) - 50 + ColumnLayout.padding)
    let empty = ColumnLayout.layout(column: column, members: [])
    #expect(empty.height == ColumnLayout.headerHeight + ColumnLayout.emptyBodyHeight + ColumnLayout.padding)
}

@Test("Spalte: Einfügestelle folgt der Höhe des Zeigers")
func columnInsertion() {
    let rects = [CGRect(x: 0, y: 40, width: 100, height: 60), CGRect(x: 0, y: 108, width: 100, height: 60)]
    #expect(ColumnLayout.insertionIndex(at: 0, memberRects: rects) == 0)
    #expect(ColumnLayout.insertionIndex(at: 80, memberRects: rects) == 1)
    #expect(ColumnLayout.insertionIndex(at: 500, memberRects: rects) == 2)
    #expect(ColumnLayout.insertionIndex(at: 10, memberRects: []) == 0)
    let column = CGRect(x: 0, y: 0, width: 100, height: 200)
    #expect(ColumnLayout.insertionY(index: 1, column: column, memberRects: rects) == 104)
}

@Test("Nach vorne, nach hinten, ganz nach vorne, ganz nach hinten")
func zOrder() {
    let ids = (0..<4).map { _ in UUID() }
    let items = ids.enumerated().map { CardGeometry.Item(id: $1, rect: .zero, z: $0 * 10) }
    func order(_ r: [UUID: Int]) -> [Int] { ids.sorted { r[$0]! < r[$1]! }.map { ids.firstIndex(of: $0)! } }
    #expect(order(ZOrder.reordered(items, selected: [ids[1]], .forward)) == [0, 2, 1, 3])
    #expect(order(ZOrder.reordered(items, selected: [ids[1]], .backward)) == [1, 0, 2, 3])
    #expect(order(ZOrder.reordered(items, selected: [ids[0], ids[2]], .front)) == [1, 3, 0, 2])
    #expect(order(ZOrder.reordered(items, selected: [ids[3], ids[1]], .back)) == [1, 3, 0, 2])
    #expect(order(ZOrder.reordered(items, selected: [ids[3]], .forward)) == [0, 1, 2, 3])
}

@MainActor
@Test("Unterboards: Eltern, Weg, Nachkommen und verwaiste Boards")
func boardTree() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    func board(_ name: String, nested: Bool) -> Board {
        let b = Board(name: name, sortIndex: 0)
        b.isNested = nested
        context.insert(b)
        return b
    }
    func link(_ child: Board, on parent: Board, kind: CardKind = .board) -> Card {
        let card = Card(kind: kind, x: 0, y: 0)
        card.refBoard = child.uid
        context.insert(card)
        card.board = parent
        return card
    }
    let top = board("Reise", nested: false)
    let norway = board("Norwegen", nested: true)
    let bergen = board("Bergen", nested: true)
    let lost = board("Verwaist", nested: true)
    _ = link(norway, on: top)
    _ = link(bergen, on: norway)
    _ = link(norway, on: bergen, kind: .shortcut)  // Verknüpfung zählt nicht als Eltern
    try context.save()
    #expect(BoardTree.parent(of: bergen, in: context)?.uid == norway.uid)
    #expect(BoardTree.parent(of: top, in: context) == nil)
    #expect(BoardTree.path(to: bergen, in: context).map(\.name) == ["Reise", "Norwegen", "Bergen"])
    #expect(BoardTree.children(of: top, in: context).map(\.name) == ["Norwegen"])
    #expect(Set(BoardTree.descendants(of: top, in: context).map(\.name)) == ["Norwegen", "Bergen"])
    #expect(BoardTree.contains(top, bergen, in: context))
    #expect(!BoardTree.contains(bergen, top, in: context))
    #expect(BoardTree.orphans(in: context).map(\.name) == ["Verwaist"])
    _ = lost
    // Board-Karte von Norwegen löschen: Norwegen und darin Bergen werden verwaist und aufgeräumt.
    for card in top.cards { context.delete(card) }
    try context.save()
    #expect(BoardTree.removeOrphans(in: context) == 3)
    #expect(try context.fetch(FetchDescriptor<Board>()).map(\.name) == ["Reise"])
}

@Test("Kopien: Spalte nimmt ihre Karten mit, Board-Karten werden Verknüpfungen")
func copiesRemap() {
    let board = UUID(), column = UUID(), inside = UUID(), loose = UUID(), sub = UUID()
    func snap(_ id: UUID, _ kind: CardKind, column: UUID? = nil) -> CardSnapshot {
        let card = Card(kind: kind, x: 0, y: 0)
        card.uid = id
        var s = CardSnapshot(card)
        s.boardUID = board
        s.columnUID = column
        s.inInbox = true
        if kind == .board { s.refBoard = sub }
        return s
    }
    let copies = CardClipboard.duplicated([snap(column, .column), snap(inside, .text, column: column),
                                           snap(loose, .text, column: UUID()), snap(sub, .board)],
                                          boardUID: board, frontZ: 0)
    let newColumn = copies.first { $0.kind == .column }!
    #expect(copies.first { $0.columnUID != nil }?.columnUID == newColumn.uid)
    #expect(copies.filter { $0.columnUID != nil }.count == 1)
    #expect(copies.allSatisfy { !$0.inInbox })
    #expect(copies.contains { $0.kind == .shortcut && $0.refBoard == sub })
    #expect(!copies.contains { $0.kind == .board })
}

@Test("Karten aus Version 1 (ohne neue Felder) werden gelesen")
func decodesV1Snapshot() throws {
    let json = """
    {"uid":"\(UUID().uuidString)","kindRaw":"text","x":1,"y":2,"width":3,"height":4,"zIndex":5,
     "text":"Hallo","linkURL":"","linkTitle":"","imageFile":"","createdAt":0,"modifiedAt":0}
    """
    let snap = try JSONDecoder().decode(CardSnapshot.self, from: Data(json.utf8))
    #expect(snap.text == "Hallo" && snap.boardUID == nil && snap.refBoard == nil && !snap.locked && !snap.inInbox)
    let round = try JSONDecoder().decode(CardSnapshot.self, from: JSONEncoder().encode(snap))
    #expect(round == snap)
}

@MainActor
@Test("Sicherung: „Hinzufügen“ zieht Verweise auf Unterboards und Spalten mit")
func backupRemapsReferences() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let top = Board(name: "Oben", sortIndex: 0), sub = Board(name: "Unten", sortIndex: 1)
    sub.isNested = true
    context.insert(top); context.insert(sub)
    let boardCard = Card(kind: .board, x: 0, y: 0)
    boardCard.refBoard = sub.uid
    let column = Card(kind: .column, x: 0, y: 100)
    let member = Card(kind: .text, x: 0, y: 0)
    member.columnUID = column.uid
    for card in [boardCard, column, member] { context.insert(card); card.board = top }
    try context.save()
    let manifest = try Backup.manifest(from: context)
    let result = try Backup.apply(manifest, imageMapping: [:], mode: .add, in: context)
    #expect(result.boards == 2 && result.boardIDs.count == 1)
    let newTop = try #require(CardHistory.board(result.boardIDs[0], in: context))
    let newCards = newTop.cards
    let newBoardCard = try #require(newCards.first { $0.kind == .board })
    let newSub = try #require(newBoardCard.refBoard.flatMap { CardHistory.board($0, in: context) })
    #expect(newSub.uid != sub.uid && newSub.name == "Unten" && newSub.isNested)
    let newColumn = try #require(newCards.first { $0.kind == .column })
    #expect(newCards.first { $0.kind == .text }?.columnUID == newColumn.uid)
    #expect(newColumn.uid != column.uid)
}
