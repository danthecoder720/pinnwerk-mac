import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Phase 11 (Planen). Datenbanken im Arbeitsspeicher oder in einem eigenen Ordner unter /tmp.

@MainActor
@Test("Eine Datenbank aus Schema 5 geht mit Schema 6 ohne Verlust auf")
func migratesV5Store() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-Migration6-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), audioID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV5.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV5.Board(name: "Musik", sortIndex: 0)
        board.uid = boardID
        context.insert(board)
        let audio = SchemaV5.Card(kind: .audio, x: 0, y: 0, width: 300, height: 84)
        audio.uid = audioID
        (audio.mediaFile, audio.duration, audio.artist, audio.text, audio.color) = ("a.mp3", 187, "Band", "Lied", "sky")
        context.insert(audio)
        audio.board = board
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let board = try #require(try context.fetch(FetchDescriptor<Board>()).first)
    let audio = try #require(board.cards.first { $0.uid == audioID })
    #expect(board.uid == boardID && audio.kind == .audio && audio.mediaFile == "a.mp3" && audio.duration == 187
            && audio.artist == "Band" && audio.text == "Lied" && audio.color == "sky")
    #expect(audio.items.isEmpty && audio.swatch == "" && audio.swatchFormat == "")
    let list = Card(kind: .tasks, x: 0, y: 200, width: 240, height: 80)
    list.items = TaskList.encode([TaskItem(text: "Zelt")])
    context.insert(list)
    list.board = board
    try context.save()
    #expect(BoardTree.cardCount(of: board) == 2)
}

@Test("Bearbeiten behält Häkchen und Datum an ihrer Aufgabe")
func mergesTaskLines() {
    let due = Date(timeIntervalSince1970: 1_800_000_000)
    let old = [TaskItem(text: "Zelt", done: true), TaskItem(text: "Kocher", due: due), TaskItem(text: "Lampe")]
    // Eine Zeile oben eingefügt: Text-Treffer gehen vor der Stelle.
    let a = TaskList.merged(old, lines: ["Brot", "Zelt", "Kocher", "Lampe"])
    #expect(a.map(\.text) == ["Brot", "Zelt", "Kocher", "Lampe"])
    #expect(a[1].id == old[0].id && a[1].done && a[2].due == due && !a[0].done && a[0].due == nil)
    // Text einer Zeile geändert: Die Aufgabe an derselben Stelle bleibt.
    let b = TaskList.merged(old, lines: ["Zelt", "Gaskocher", "Lampe"])
    #expect(b[1].id == old[1].id && b[1].due == due && b[1].text == "Gaskocher")
    // Leere Zeilen fallen beim Beenden weg.
    let c = TaskList.merged(old, lines: ["Zelt", "", "  ", "Lampe"], dropEmpty: true)
    #expect(c.map(\.text) == ["Zelt", "Lampe"] && c[0].done)
    #expect(TaskList.decode(TaskList.encode(old)) == old && TaskList.decode(Data()).isEmpty && TaskList.decode(Data([1, 2])).isEmpty)
    #expect(TaskList.summary(old) == "1 von 3 erledigt" && TaskList.summary([]) == "Keine Aufgaben")
    #expect(TaskList.editorText(old) == "Zelt\nKocher\nLampe")
}

@Test("Fälligkeit: kurze Angabe, überfällig, Startwert morgen 9 Uhr")
func dueDates() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12)))
    func at(_ day: Int, _ hour: Int, month: Int = 11, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    #expect(TaskList.dueText(at(30, 9), now: now, calendar: calendar) == "Heute 09:00")
    #expect(TaskList.dueText(at(1, 14, month: 12), now: now, calendar: calendar) == "Morgen 14:00")
    #expect(TaskList.dueText(at(29, 8), now: now, calendar: calendar) == "Gestern")
    #expect(TaskList.dueText(at(5, 9, month: 12), now: now, calendar: calendar) == "Sa., 5. Dez.")
    #expect(TaskList.dueText(at(5, 9, month: 1, year: 2027), now: now, calendar: calendar).hasSuffix("2027"))
    #expect(TaskList.defaultDue(now: now, calendar: calendar) == at(1, 9, month: 12))
    #expect(TaskList.isOverdue(TaskItem(text: "a", due: at(30, 9)), now: now))
    #expect(!TaskList.isOverdue(TaskItem(text: "a", done: true, due: at(30, 9)), now: now))
    #expect(!TaskList.isOverdue(TaskItem(text: "a"), now: now))
}

@Test("Aufgabenliste: Zeilen, Kreise und Höhe")
func taskLayout() {
    let layout = TaskLayout(width: 240, count: 3)
    #expect(layout.rows.count == 3 && layout.rows[1].minY == 12 + 28 && layout.checks[0].width == 16)
    #expect(layout.check(at: CGPoint(x: 18, y: 12 + 28 + 14)) == 1)
    #expect(layout.check(at: CGPoint(x: 120, y: 26)) == nil)
    #expect(TaskLayout.height(count: 0) == 52 && TaskLayout.height(count: 3) == 108)
}

@Test("Farben: HEX, RGB und HSL hin und zurück")
func swatchColors() throws {
    let c = try #require(SwatchColor(hex: "#4A90D9"))
    #expect(c.hex == "#4A90D9" && c.text(.rgb) == "rgb(74, 144, 217)" && c.text(.hsl) == "hsl(211, 65%, 57%)")
    #expect(SwatchColor(hex: "48d")?.hex == "#4488DD" && SwatchColor(hex: "#12345") == nil && SwatchColor(hex: "zzzzzz") == nil)
    #expect(SwatchColor.parse("rgb(74, 144, 217)") == c)
    #expect(SwatchColor.parse("74 144 217") == c)
    #expect(SwatchColor.parse("hsl(211, 65%, 57%)")?.hex.prefix(3) == "#49" || SwatchColor.parse("hsl(211, 65%, 57%)")?.hex.prefix(3) == "#4A")
    #expect(SwatchColor.parse("rgb(300, 0, 0)") == nil && SwatchColor.parse("Himmel") == nil)
    #expect(SwatchColor(h: 0, s: 1, l: 0.5).hex == "#FF0000" && SwatchColor(h: 120, s: 1, l: 0.25).hex == "#008000")
    #expect(SwatchColor(hex: "#FFFFFF")!.text(.hsl) == "hsl(0, 0%, 100%)")
    #expect(SwatchColor(hex: "#F5E6A8")!.isLight && !SwatchColor(hex: "#1F3A5F")!.isLight)
    #expect(SwatchFormat.named("rgb") == .rgb && SwatchFormat.named("x") == .hex)
}

@MainActor
@Test("Aufgaben und Farben gehen durch Kopieren, Text für andere Apps und Sicherung")
func planningSurvivesCopies() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Planen", sortIndex: 0)
    context.insert(board)
    let list = Card(kind: .tasks, x: 0, y: 0, width: 240, height: 80)
    let items = [TaskItem(text: "Zelt", done: true), TaskItem(text: "Kocher", due: Date(timeIntervalSince1970: 1_800_000_000))]
    list.items = TaskList.encode(items)
    let swatch = Card(kind: .swatch, x: 300, y: 0, width: 180, height: 180)
    (swatch.swatch, swatch.swatchFormat, swatch.text) = ("#4A90D9", "rgb", "Himmel")
    for c in [list, swatch] { context.insert(c); c.board = board }
    try context.save()
    let copy = try #require(CardClipboard.duplicated([CardSnapshot(list)], boardUID: board.uid, frontZ: 3).first)
    #expect(TaskList.decode(copy.items) == items)
    #expect(CardClipboard.plainText([CardSnapshot(list), CardSnapshot(swatch)]) == "☑ Zelt\n☐ Kocher\n\nHimmel rgb(74, 144, 217)")
    let manifest = try JSONDecoder().decode(Backup.Manifest.self, from: JSONEncoder().encode(Backup.manifest(from: context)))
    #expect(manifest.version == 7)
    let result = try Backup.apply(manifest, imageMapping: [:], mode: .add, in: context)
    let restored = try #require(CardHistory.board(result.boardIDs[0], in: context))
    #expect(restored.cards.first { $0.kind == .tasks }.map { TaskList.decode($0.items) } == items)
    let s = try #require(restored.cards.first { $0.kind == .swatch })
    #expect(s.swatch == "#4A90D9" && s.swatchFormat == "rgb" && s.text == "Himmel")
}

@MainActor
@Test("Erinnerungen: nur offene Aufgaben mit Datum in der Zukunft und „Erinnern“ an")
func plannedReminders() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Reise", sortIndex: 0)
    context.insert(board)
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let soon = TaskItem(text: "Zelt kaufen", due: now.addingTimeInterval(3600))
    let items = [
        soon,
        TaskItem(text: "Erledigt", done: true, due: now.addingTimeInterval(3600)),
        TaskItem(text: "Vorbei", due: now.addingTimeInterval(-60)),
        TaskItem(text: "Leise", due: now.addingTimeInterval(3600), remind: false),
        TaskItem(text: "Ohne Datum"),
        TaskItem(text: "  ", due: now.addingTimeInterval(7200)),
    ]
    let card = Card(kind: .tasks, x: 0, y: 0, width: 240, height: TaskLayout.height(count: items.count))
    card.items = TaskList.encode(items)
    let other = Card(kind: .text, x: 0, y: 300)
    for c in [card, other] { context.insert(c); c.board = board }
    try context.save()
    let planned = PlannedReminder.all(in: context, now: now)
    #expect(planned.count == 2)
    #expect(planned.first == PlannedReminder(id: "pinnwerk.task.\(soon.id.uuidString)", title: "Zelt kaufen",
                                             body: "Board „Reise“", date: soon.date(), cardID: card.uid))
    #expect(planned.last?.title == "Aufgabe")
}

private extension TaskItem {
    func date() -> Date { due ?? .distantPast }
}
