import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Phase 10a (Kreativ). Alle Datenbanken liegen im Arbeitsspeicher oder in einem eigenen
// Ordner unter /tmp, nie bei den echten Daten.

@MainActor
@Test("Eine Datenbank aus Schema 2 geht mit Schema 3 ohne Verlust auf")
func migratesV2Store() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-Migration3-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), subID = UUID(), columnID = UUID(), memberID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV2.Board(name: "Reiseideen", sortIndex: 2)
        board.uid = boardID
        board.zoom = 1.5
        let sub = SchemaV2.Board(name: "Norwegen", sortIndex: 0)
        sub.uid = subID
        sub.isNested = true
        context.insert(board)
        context.insert(sub)
        let boardCard = SchemaV2.Card(kind: .board, x: 10, y: 20)
        boardCard.refBoard = subID
        let column = SchemaV2.Card(kind: .column, x: 300, y: 0, width: 260, height: 180)
        column.uid = columnID
        column.text = "Packliste"
        let member = SchemaV2.Card(kind: .text, x: 310, y: 50)
        member.uid = memberID
        member.text = "Wanderschuhe"
        member.columnUID = columnID
        member.order = 1
        member.locked = true
        let inbox = SchemaV2.Card(kind: .link, x: 0, y: 0)
        inbox.linkURL = "https://example.org"
        inbox.inInbox = true
        for card in [boardCard, column, member, inbox] {
            context.insert(card)
            card.board = board
        }
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let boards = try context.fetch(FetchDescriptor<Board>())
    #expect(boards.count == 2)
    let board = try #require(boards.first { $0.uid == boardID })
    #expect(board.name == "Reiseideen" && board.sortIndex == 2 && board.zoom == 1.5)
    #expect(board.color == "" && board.symbol == "")
    let sub = try #require(boards.first { $0.uid == subID })
    #expect(sub.isNested)
    #expect(board.cards.count == 4)
    #expect(board.cards.first { $0.kind == .board }?.refBoard == subID)
    let member = try #require(board.cards.first { $0.uid == memberID })
    #expect(member.text == "Wanderschuhe" && member.columnUID == columnID && member.order == 1 && member.locked)
    #expect(board.cards.first { $0.kind == .link }?.inInbox == true)
    #expect(board.cards.allSatisfy { $0.color == "" && $0.fromCard == nil && $0.toCard == nil })
    // Weiterarbeiten: Farbe und Pfeil speichern.
    member.color = CardColor.sand.rawValue
    let arrow = Card(kind: .arrow, x: 0, y: 0)
    arrow.fromCard = columnID
    arrow.toCard = memberID
    context.insert(arrow)
    arrow.board = board
    try context.save()
    #expect(BoardTree.cardCount(of: board) == 4)
}

@Test("Pfeilenden liegen am Kartenrand, mit Abstand")
func arrowEndpoints() throws {
    let a = CGRect(x: 0, y: 0, width: 100, height: 100)
    let b = CGRect(x: 300, y: 0, width: 100, height: 100)
    let ends = try #require(ArrowGeometry.endpoints(from: a, to: b))
    #expect(abs(Double(ends.start.x) - (100 + ArrowGeometry.gap)) < 0.001)
    #expect(abs(Double(ends.end.x) - (300 - ArrowGeometry.gap)) < 0.001)
    #expect(ends.start.y == 50 && ends.end.y == 50)
    // Senkrecht untereinander.
    let c = CGRect(x: 0, y: 200, width: 100, height: 60)
    let down = try #require(ArrowGeometry.endpoints(from: a, to: c))
    #expect(abs(Double(down.start.y) - (100 + ArrowGeometry.gap)) < 0.001)
    #expect(abs(Double(down.end.y) - (200 - ArrowGeometry.gap)) < 0.001)
    // Überlappende Karten: kein Pfeil.
    #expect(ArrowGeometry.endpoints(from: a, to: CGRect(x: 50, y: 50, width: 100, height: 100)) == nil)
    // Abstand zur Strecke, für das Anklicken.
    #expect(ArrowGeometry.distance(from: CGPoint(x: 50, y: 10), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)) == 10)
    #expect(ArrowGeometry.distance(from: CGPoint(x: -3, y: 4), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)) == 5)
}

@MainActor
@Test("Kopien nehmen Pfeile nur mit, wenn beide Karten mitkommen")
func copiesKeepArrowsBetweenCopies() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "B", sortIndex: 0)
    context.insert(board)
    let a = Card(kind: .text, x: 0, y: 0), b = Card(kind: .text, x: 300, y: 0), c = Card(kind: .text, x: 600, y: 0)
    a.color = CardColor.coral.rawValue
    let ab = Card(kind: .arrow, x: 0, y: 0), bc = Card(kind: .arrow, x: 0, y: 0)
    (ab.fromCard, ab.toCard, ab.color) = (a.uid, b.uid, CardColor.sky.rawValue)
    (bc.fromCard, bc.toCard) = (b.uid, c.uid)
    for card in [a, b, c, ab, bc] { context.insert(card); card.board = board }
    let snapshots = [a, b, ab, bc].map(CardSnapshot.init)
    let copies = CardClipboard.duplicated(snapshots, boardUID: board.uid, frontZ: 10)
    #expect(copies.count == 3)
    let arrows = copies.filter { $0.kind == .arrow }
    #expect(arrows.count == 1)
    let arrow = try #require(arrows.first)
    let copyA = try #require(copies.first { $0.kind == .text && $0.x == 20 })
    let copyB = try #require(copies.first { $0.kind == .text && $0.x == 320 })
    #expect(arrow.fromCard == copyA.uid && arrow.toCard == copyB.uid && arrow.color == "sky")
    #expect(copyA.color == "coral")
    // Der Umriss zählt nur Karten, nicht die Pfeile (die liegen bei 0, 0).
    #expect(CardClipboard.union(snapshots)?.minX == 0)
    #expect(CardClipboard.plainText(snapshots).contains("Pfeil") == false)
}

@Test("Snapshots aus Schema 2 (ohne Farbe und Pfeil) lassen sich lesen")
func decodesV2Snapshot() throws {
    let json = """
    {"uid":"\(UUID().uuidString)","kindRaw":"text","x":1,"y":2,"width":200,"height":120,"zIndex":0,
     "text":"Alt","linkURL":"","linkTitle":"","imageFile":"","createdAt":0,"modifiedAt":0,"locked":true}
    """
    let snapshot = try JSONDecoder().decode(CardSnapshot.self, from: Data(json.utf8))
    #expect(snapshot.color == "" && snapshot.fromCard == nil && snapshot.toCard == nil && snapshot.locked)
}

@MainActor
@Test("Sicherung: Farben, Symbole und Pfeile kommen beim Hinzufügen mit neuen IDs an")
func backupKeepsColorsAndArrows() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Kreativ", sortIndex: 0)
    board.color = CardColor.rose.rawValue
    board.symbol = "heart"
    context.insert(board)
    let a = Card(kind: .text, x: 0, y: 0), b = Card(kind: .text, x: 300, y: 0)
    a.color = CardColor.sage.rawValue
    let arrow = Card(kind: .arrow, x: 0, y: 0)
    (arrow.fromCard, arrow.toCard, arrow.color) = (a.uid, b.uid, CardColor.lavender.rawValue)
    for card in [a, b, arrow] { context.insert(card); card.board = board }
    try context.save()
    let manifest = try Backup.manifest(from: context)
    let data = try JSONEncoder().encode(manifest)
    let decoded = try JSONDecoder().decode(Backup.Manifest.self, from: data)
    #expect(decoded.version == Backup.formatVersion)
    let result = try Backup.apply(decoded, imageMapping: [:], mode: .add, in: context)
    let copy = try #require(CardHistory.board(result.boardIDs[0], in: context))
    #expect(copy.uid != board.uid && copy.color == "rose" && copy.symbol == "heart")
    let newArrow = try #require(copy.cards.first { $0.kind == .arrow })
    let newA = try #require(copy.cards.first { $0.kind == .text && $0.x == 0 })
    let newB = try #require(copy.cards.first { $0.kind == .text && $0.x == 300 })
    #expect(newArrow.fromCard == newA.uid && newArrow.toCard == newB.uid && newArrow.color == "lavender")
    #expect(newA.uid != a.uid && newA.color == "sage")
    #expect(result.cards == 3)
}

@Test("Farben: Namen, automatische Board-Farbe, Symbole")
func colorsAndSymbols() {
    #expect(CardColor.named("") == nil && CardColor.named("rot") == nil && CardColor.named("sand") == .sand)
    let id = UUID()
    #expect(CardColor.automatic(for: id) == CardColor.automatic(for: id))
    #expect(CardColor.forBoard(raw: "sky", id: id) == .sky)
    #expect(CardColor.forBoard(raw: "", id: id) == CardColor.automatic(for: id))
    // Über viele Boards kommen alle Farben vor.
    let used = Set((0..<200).map { _ in CardColor.automatic(for: UUID()) })
    #expect(used.count == CardColor.allCases.count)
    #expect(BoardSymbol.resolved("") == BoardSymbol.standard)
    #expect(BoardSymbol.resolved("gibtsnicht") == BoardSymbol.standard)
    #expect(BoardSymbol.resolved("heart") == "heart")
    #expect(Set(BoardSymbol.all.map(\.name)).count == BoardSymbol.all.count)
    #expect(Set(CardColor.allCases.map(\.title)).count == CardColor.allCases.count)
}

@MainActor
@Test("Beim Start verschwinden Pfeile ohne Karten und Pfeile in fremde Boards")
func removesDanglingArrows() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let one = Board(name: "Eins", sortIndex: 0), two = Board(name: "Zwei", sortIndex: 1)
    context.insert(one); context.insert(two)
    let a = Card(kind: .text, x: 0, y: 0), b = Card(kind: .text, x: 300, y: 0), far = Card(kind: .text, x: 0, y: 0)
    let inbox = Card(kind: .text, x: 0, y: 0)
    inbox.inInbox = true
    for card in [a, b, inbox] { context.insert(card); card.board = one }
    context.insert(far); far.board = two
    func arrow(_ from: UUID?, _ to: UUID?) -> Card {
        let arrow = Card(kind: .arrow, x: 0, y: 0)
        (arrow.fromCard, arrow.toCard) = (from, to)
        context.insert(arrow)
        arrow.board = one
        return arrow
    }
    let ok = arrow(a.uid, b.uid), toInbox = arrow(a.uid, inbox.uid)
    _ = arrow(a.uid, UUID()); _ = arrow(a.uid, far.uid); _ = arrow(nil, nil); _ = arrow(a.uid, a.uid)
    try context.save()
    #expect(ArrowGeometry.removeDangling(in: context) == 4)
    try context.save()
    let left = try context.fetch(FetchDescriptor<Card>()).filter { $0.kind == .arrow }.map(\.uid)
    #expect(Set(left) == [ok.uid, toInbox.uid])
}
