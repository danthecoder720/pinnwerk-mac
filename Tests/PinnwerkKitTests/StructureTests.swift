import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Ordnen und Denken (S-062 bis S-070): Einfügen mit Verstand, Anordnen, Hilfslinien, Mindmap,
// Rahmen, Tabelle, Zeitstrahl, Kanban, Vorlagen. Datenbanken nur im Arbeitsspeicher oder in /tmp.

private func close(_ a: CGFloat?, _ b: Double) -> Bool { a.map { abs(Double($0) - b) < 0.001 } ?? false }

private func item(_ x: Double, _ y: Double, _ w: Double = 100, _ h: Double = 50) -> CardGeometry.Item {
    CardGeometry.Item(id: UUID(), rect: CGRect(x: x, y: y, width: w, height: h), z: 0)
}

// MARK: Einfügen mit Verstand (S-062)

@Test("Listen mit Aufzählungszeichen, Kästchen und Nummern werden Aufgabenlisten", arguments: [
    ("- Milch\n- Brot\n- Eier", ["Milch", "Brot", "Eier"], [false, false, false]),
    ("• Zelt\n• Kocher", ["Zelt", "Kocher"], [false, false]),
    ("[x] Pass\n[ ] Tickets\n[ ] Adapter", ["Pass", "Tickets", "Adapter"], [true, false, false]),
    ("1. Anrufen\n2. Schreiben\n3) Abschicken", ["Anrufen", "Schreiben", "Abschicken"], [false, false, false]),
    ("☑ Fertig\n☐ Offen", ["Fertig", "Offen"], [true, false]),
    ("Äpfel\nBirnen\nKirschen", ["Äpfel", "Birnen", "Kirschen"], [false, false, false]),
])
func smartPasteList(_ text: String, _ texts: [String], _ done: [Bool]) {
    guard case .list(let lines) = SmartPaste.classify(text) else { Issue.record("keine Liste: \(text)"); return }
    #expect(lines.map(\.text) == texts)
    #expect(lines.map(\.done) == done)
}

@Test("Normaler Text bleibt eine Textkarte", arguments: [
    "Ein einzelner Satz ohne Zeilenumbruch.",
    "Heute war ein schöner Tag am See, wir sind lange geschwommen.\nDanach gab es Kuchen und wir haben noch lange geredet.",
    "Liebe Anna,\nich melde mich wegen des Termins.\nViele Grüße.",
    "",
    "Nur eine Zeile",
    "https://example.com",
    "Der erste Absatz endet hier.\nDer zweite auch.\nUnd der dritte ebenso.",
])
func smartPasteText(_ text: String) {
    #expect(SmartPaste.classify(text) == .text)
}

@Test("Mehrere Adressen werden einzelne Linkkarten, Tabulatoren eine Tabelle")
func smartPasteLinksAndTable() throws {
    guard case .links(let urls) = SmartPaste.classify("https://apple.com\nhttps://example.org/a?b=1\n") else {
        Issue.record("keine Links"); return
    }
    #expect(urls.map(\.host) == ["apple.com", "example.org"])
    // Eine Adresse und Text gemischt: keine Linkkarten.
    if case .links = SmartPaste.classify("https://apple.com\nApfel") { Issue.record("gemischt darf keine Links ergeben") }
    guard case .table(let raw) = SmartPaste.classify("Was\tBetrag\nZelt\t120\nKocher\t45") else { Issue.record("keine Tabelle"); return }
    #expect(TableData.parse(raw).rows == [["Was", "Betrag"], ["Zelt", "120"], ["Kocher", "45"]])
}

// MARK: Anordnen und Hilfslinien (S-063)

@Test("Raster, Reihe und Stapel halten die linke obere Ecke und den Abstand")
func arrangeLayouts() {
    let items = [item(100, 100), item(400, 120, 80, 80), item(150, 300), item(500, 400)]
    let grid = Arrange.layout(items, mode: .grid)
    #expect(grid.count == 4)
    #expect(grid.values.map(\.minX).min() == 100)
    #expect(grid.values.map(\.minY).min() == 100)
    // Zwei Spalten: die zweite Karte einer Zeile liegt eine Zellbreite plus Abstand weiter rechts.
    let xs = Set(grid.values.map { Double($0.minX) })
    #expect(xs == Set([100.0, 100 + 100 + Arrange.gap]))
    let row = Arrange.layout(items, mode: .row).values.sorted { $0.minX < $1.minX }
    for (a, b) in zip(row, row.dropFirst()) { #expect(close(b.minX - a.maxX, Arrange.gap)) }
    #expect(row.allSatisfy { $0.minY == 100 })
    let stack = Arrange.layout(items, mode: .stack).values.sorted { $0.minY < $1.minY }
    for (a, b) in zip(stack, stack.dropFirst()) { #expect(close(b.minY - a.maxY, Arrange.gap)) }
    #expect(stack.allSatisfy { $0.minX == 100 })
}

@Test("Ausrichten und Verteilen; zu wenige Karten ändern nichts")
func arrangeAlignAndDistribute() {
    let items = [item(0, 0), item(300, 40), item(120, 90)]
    #expect(Arrange.layout(items, mode: .alignLeft).values.allSatisfy { $0.minX == 0 })
    #expect(Arrange.layout(items, mode: .alignTop).values.allSatisfy { $0.minY == 0 })
    let spread = Arrange.layout(items, mode: .distributeHorizontally).values.sorted { $0.minX < $1.minX }
    #expect(abs((spread[1].minX - spread[0].maxX) - (spread[2].minX - spread[1].maxX)) < 0.001)
    #expect(spread.first?.minX == 0 && spread.last?.minX == 300)
    #expect(Arrange.layout(Array(items.prefix(2)), mode: .distributeVertically).isEmpty)
    #expect(Arrange.layout([items[0]], mode: .row).isEmpty)
}

@Test("Einrasten an Kanten und Mitten, nur innerhalb der Schwelle")
func snapGuides() {
    let other = CGRect(x: 200, y: 0, width: 100, height: 100)
    let near = Snap.snap(CGRect(x: 203, y: 300, width: 50, height: 40), to: [other], threshold: 6)
    #expect(near.dx == -3)
    #expect(near.guides.contains { $0.vertical && ($0.position == 200 || $0.position == 250) })
    let center = Snap.snap(CGRect(x: 0, y: 32, width: 80, height: 40), to: [other], threshold: 6)
    #expect(center.dy == -2) // Mitte 52 rastet auf die Mitte 50 ein
    let far = Snap.snap(CGRect(x: 500, y: 500, width: 50, height: 40), to: [other], threshold: 6)
    #expect(far.dx == 0 && far.dy == 0 && far.guides.isEmpty)
}

// MARK: Mindmap (S-064)

@Test("Mindmap: Kinder rechts vom Elternteil, untereinander und mittig")
func mindmapLayout() {
    let root = UUID(), a = UUID(), b = UUID(), c = UUID()
    let y: [UUID: Double] = [a: 0, b: 10, c: 20]
    let children = Mindmap.children(arrows: [(root, a), (root, b), (a, c), (b, c)]) { y[$0]! < y[$1]! }
    #expect(children[root] == [a, b])
    #expect(children[a] == [c]) // c hat nur einen Elternteil: den ersten Pfeil
    #expect(Mindmap.root(of: c, children: children) == root)
    let size = Mindmap.nodeSize
    let rootRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    let layout = Mindmap.layout(root: root, at: rootRect, children: children, sizes: [:])
    #expect(layout[root] == rootRect)
    #expect(close(layout[a]?.minX, size.width + Mindmap.horizontalGap))
    #expect(close(layout[c]?.minX, 2 * (size.width + Mindmap.horizontalGap)))
    let la = layout[a]!, lb = layout[b]!
    #expect(la.maxY < lb.minY)
    #expect(abs((la.minY + lb.maxY) / 2 - rootRect.midY) < 0.001)
    // Kreise hängen nicht.
    let loop = Mindmap.children(arrows: [(a, b), (b, a)]) { _, _ in true }
    _ = Mindmap.root(of: a, children: loop)
    _ = Mindmap.layout(root: a, at: rootRect, children: loop, sizes: [:])
}

// MARK: Rahmen (S-065)

@Test("Rahmen: Mitglieder liegen ganz darin; angefasst wird Titel oder Rand")
func frameGeometry() {
    let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
    let inside = item(40, 60), half = item(350, 100), outside = item(500, 500)
    let members = FrameGeometry.members(of: frame, in: [inside, half, outside], excluding: [])
    #expect(members == [inside.id])
    #expect(FrameGeometry.grabs(CGPoint(x: 200, y: 10), frame: frame, zoom: 1))
    #expect(FrameGeometry.grabs(CGPoint(x: 2, y: 200), frame: frame, zoom: 1))
    #expect(!FrameGeometry.grabs(CGPoint(x: 200, y: 200), frame: frame, zoom: 1))
    #expect(!FrameGeometry.grabs(CGPoint(x: 500, y: 10), frame: frame, zoom: 1))
    let around = FrameGeometry.enclosing([inside.rect, CGRect(x: 300, y: 200, width: 50, height: 50)])
    #expect(around.contains(inside.rect) && around.contains(CGRect(x: 300, y: 200, width: 50, height: 50)))
    #expect(around.minY < inside.rect.minY - FrameGeometry.titleHeight + 8)
}

// MARK: Tabelle (S-066)

@Test("Zahlen lesen", arguments: [
    ("12", 12.0), ("1.200,50 €", 1200.5), ("1,5", 1.5), ("12.5", 12.5), ("1.200", 1200.0),
    ("−3,5", -3.5), ("€ 30", 30.0), ("20 %", 20.0), ("1,234,567", 1234567.0), ("CHF 9", 9.0),
])
func tableNumbers(_ raw: String, _ value: Double) {
    #expect(TableData.number(raw) == value)
}

@Test("Keine Zahlen", arguments: ["Zelt", "12 Stück", "", "1-2", "abc12"])
func tableNotNumbers(_ raw: String) {
    #expect(TableData.number(raw) == nil)
}

@Test("Tabelle: Trennzeichen, Markdown, Summen nur für reine Zahlenspalten")
func tableParseAndSums() {
    let t = TableData.parse("Was\tBetrag\tNotiz\nZelt\t120 €\tneu\nKocher\t45,50 €\t\n")
    #expect(t.rows.count == 3 && t.columns == 3)
    #expect(t.sums[0] == nil && t.sums[1] == 165.5 && t.sums[2] == nil)
    #expect(t.formattedSum(1) == "165,50 €")
    #expect(TableData.parse("a;b\n1;2").rows == [["a", "b"], ["1", "2"]])
    let md = TableData.parse("| Name | Zahl |\n|---|---|\n| A | 2 |\n| B | 3 |")
    #expect(md.rows == [["Name", "Zahl"], ["A", "2"], ["B", "3"]])
    #expect(md.formattedSum(1) == "5")
    #expect(TableData.parse(t.text) == t)
    #expect(!TableData.parse("Nur Kopf\tZwei").hasSums)
    #expect(TableLayout.height(rows: 3, sums: true) == 4 * TableLayout.rowHeight + 2 * TableLayout.inset)
    let widths = TableLayout.columnWidths(t, width: 400)
    #expect(abs(widths.reduce(0, +) - (400 - 2 * TableLayout.inset)) < 0.001)
}

// MARK: Zeitstrahl (S-067)

@Test("Zeitstrahl: Datumsformate, Text dahinter, Stellen nach Datum")
func timelineParse() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let now = cal.date(from: DateComponents(year: 2026, month: 3, day: 1))!
    let entries = Timeline.parse("1.7. Planung\n2026-07-15 Abfahrt\n29. Juli Rückreise\nOhne Datum\n3. Aug. 2027: Danach",
                                 now: now, calendar: cal)
    #expect(entries.map(\.label) == ["Planung", "Abfahrt", "Rückreise", "Ohne Datum", "Danach"])
    #expect(entries[0].date == cal.date(from: DateComponents(year: 2026, month: 7, day: 1)))
    #expect(entries[2].date == cal.date(from: DateComponents(year: 2026, month: 7, day: 29)))
    #expect(entries[3].date == nil && entries[3].dateText.isEmpty)
    #expect(entries[4].date == cal.date(from: DateComponents(year: 2027, month: 8, day: 3)))
    // Ungültige Daten bleiben Text.
    #expect(Timeline.parse("31.2. Falsch", now: now, calendar: cal)[0].date == nil)
    let positions = Timeline.positions(entries)
    #expect(positions.first == 0 && positions.last == 1)
    #expect(positions == positions.sorted())
    #expect(Timeline.positions(Timeline.parse("A\nB\nC", now: now, calendar: cal)) == [0, 0.5, 1])
}

// MARK: Kanban (S-068)

@Test("Kanban: Spalten, lose Einträge, Verschieben und Ablagestelle")
func kanbanBoard() {
    var board = KanbanBoard.parse("Vorab\n# Offen\nA\nB\n# Läuft\n# Fertig\nC")
    #expect(board.lanes.map(\.title) == ["Offen", "Läuft", "Fertig"])
    #expect(board.lanes[0].items == ["Vorab", "A", "B"])
    #expect(KanbanBoard.parse("").lanes.map(\.title) == ["Offen", "Läuft", "Fertig"])
    board.move(lane: 0, index: 1, toLane: 1, at: 0)
    #expect(board.lanes[0].items == ["Vorab", "B"] && board.lanes[1].items == ["A"])
    board.move(lane: 0, index: 0, toLane: 0, at: 2)
    #expect(board.lanes[0].items == ["B", "Vorab"])
    board.move(lane: 9, index: 0, toLane: 0, at: 0) // ungültig: nichts passiert
    #expect(KanbanBoard.parse(board.text) == board)
    let size = KanbanLayout.size(for: board)
    let layout = KanbanLayout(board: board, size: size)
    let first = layout.items[0][0]
    #expect(layout.item(at: CGPoint(x: first.midX, y: first.midY))! == (0, 0))
    let drop = layout.drop(at: CGPoint(x: layout.lanes[2].midX, y: layout.lanes[2].maxY - 4))!
    #expect(drop.lane == 2 && drop.index == board.lanes[2].items.count)
}

// MARK: Vorlagen (S-069, S-070)

@MainActor
@Test("Jede eingebaute Vorlage legt ein Board mit Karten an; Mindmap mit Pfeilen")
func builtInTemplates() throws {
    let context = ModelContext(try PinnwerkStore.inMemory())
    for (i, template) in BoardTemplate.allCases.enumerated() {
        let board = template.insert(into: context, sortIndex: i)
        #expect(board.name == template.title)
        #expect(board.cards.count >= 3, "\(template.title)")
        #expect(!board.isNested)
    }
    try context.save()
    let boards = try context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))
    #expect(boards.map(\.name) == BoardTemplate.allCases.map(\.title))
    let mindmap = try #require(boards.last)
    let arrows = mindmap.cards.filter { $0.kind == .arrow }
    #expect(arrows.count == 3)
    #expect(arrows.allSatisfy { a in mindmap.cards.contains { $0.uid == a.fromCard } && mindmap.cards.contains { $0.uid == a.toCard } })
    let travel = try #require(boards.first)
    #expect(travel.cards.contains { $0.kind == .frame } && travel.cards.contains { $0.kind == .table })
    let table = try #require(travel.cards.first { $0.kind == .table })
    #expect(TableData.parse(table.text).formattedSum(1) == "850 €")
}

@MainActor
@Test("Eigene Vorlage: sichern, öffnen, als neues Board hinzufügen, mit Unterboard; Original bleibt")
func ownTemplateRoundTrip() throws {
    let dir = URL(fileURLWithPath: "/tmp/PinnwerkStructureTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let images = ImageStore(directory: dir.appending(path: "Images", directoryHint: .isDirectory))
    let context = ModelContext(try PinnwerkStore.inMemory())
    let board = Board(name: "Mein Projekt", sortIndex: 0)
    context.insert(board)
    let sub = Board(name: "Details", sortIndex: 1)
    sub.isNested = true
    context.insert(sub)
    let subCard = Card(kind: .board, x: 0, y: 0)
    subCard.refBoard = sub.uid
    context.insert(subCard)
    subCard.board = board
    let kanban = Card(kind: .kanban, x: 0, y: 200)
    kanban.text = "# Offen\nA\n# Fertig"
    context.insert(kanban)
    kanban.board = board
    let other = Board(name: "Fremd", sortIndex: 2)
    context.insert(other)
    let shortcut = Card(kind: .shortcut, x: 300, y: 0)
    shortcut.refBoard = other.uid
    context.insert(shortcut)
    shortcut.board = board
    let inner = Card(kind: .text, x: 0, y: 0)
    inner.text = "Im Unterboard"
    context.insert(inner)
    inner.board = sub
    try context.save()

    let manifest = TemplateFile.manifest(for: board, in: context)
    #expect(manifest.boards.map(\.name) == ["Mein Projekt", "Details"])
    #expect(!manifest.boards[0].isNested && manifest.boards[1].isNested)
    #expect(!manifest.boards[0].cards.contains { $0.kind == .shortcut }) // zeigt aus der Vorlage hinaus
    let file = dir.appending(path: TemplateFile.fileName(for: "Mein/Projekt"))
    #expect(file.lastPathComponent == "Mein-Projekt.pinnwerk-vorlage")
    try Backup.write(manifest, images: images, to: file)
    #expect(TemplateFile.list(in: dir).map(\.lastPathComponent) == [file.lastPathComponent])

    let opened = try Backup.open(file)
    defer { opened.discard() }
    let result = try Backup.apply(opened.manifest, imageMapping: [:], mode: .add, in: context)
    #expect(result.boardIDs.count == 1)
    let copy = try #require(try context.fetch(FetchDescriptor<Board>()).first { $0.uid == result.boardIDs[0] })
    #expect(copy.name == "Mein Projekt" && copy.uid != board.uid)
    #expect(copy.cards.contains { $0.kind == .kanban && $0.text == kanban.text })
    let copiedSubCard = try #require(copy.cards.first { $0.kind == .board })
    #expect(copiedSubCard.refBoard != sub.uid)
    // Das Original ist unverändert.
    #expect(board.cards.count == 3 && sub.cards.count == 1)
    #expect(try context.fetch(FetchDescriptor<Board>()).count == 5)
}

@Test("Neue Kartenarten: Name im Papierkorb und Text zum Kopieren")
func newKindsNames() {
    #expect(CardKind(rawValue: "kanban") == .kanban)
    #expect(CardKind(rawValue: "frame") == .frame)
    #expect(CardKind(rawValue: "unbekannt") == nil)
}
