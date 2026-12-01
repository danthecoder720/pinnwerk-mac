import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Papierkorb (S-054, S-055) und automatische Sicherung (S-056, S-057).
// Datenbanken nur im Arbeitsspeicher oder in einem eigenen Ordner unter /tmp.

private func tempDir(_ name: String) throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/PinnwerkTrashTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
private func card(_ kind: CardKind = .text, _ text: String, on board: Board, in context: ModelContext, x: Double = 0, y: Double = 0) -> Card {
    let c = Card(kind: kind, x: x, y: y)
    c.text = text
    context.insert(c)
    c.board = board
    return c
}

@MainActor
@Test("Eine Datenbank aus Schema 6 geht mit Schema 7 ohne Verlust auf")
func migratesV6Store() throws {
    let dir = try tempDir("Migration7")
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), cardID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV6.Board(name: "Planung", sortIndex: 0)
        board.uid = boardID
        context.insert(board)
        let list = SchemaV6.Card(kind: .tasks, x: 4, y: 8, width: 240, height: 80)
        list.uid = cardID
        list.items = TaskList.encode([TaskItem(text: "Zelt", done: true)])
        list.swatch = "#112233"
        context.insert(list)
        list.board = board
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let board = try #require(try context.fetch(FetchDescriptor<Board>()).first)
    let list = try #require(board.cards.first { $0.uid == cardID })
    #expect(board.uid == boardID && list.kind == .tasks && TaskList.decode(list.items).first?.text == "Zelt" && list.swatch == "#112233")
    #expect(try context.fetch(FetchDescriptor<TrashItem>()).isEmpty)
    // Der neue Papierkorb lässt sich in der umgestellten Datenbank benutzen und bleibt erhalten.
    Trash.add(cards: [list], from: board, in: context)
    context.delete(list)
    try context.save()
    let reopenedContainer = try PinnwerkStore.container(at: url)
    let reopened = reopenedContainer.mainContext
    #expect(Trash.items(in: reopened).count == 1)
}

@MainActor
@Test("Gelöschte Karten kommen mit ID, Werten und Pfeil zurück auf ihr Board")
func restoresCards() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Reise", sortIndex: 0)
    context.insert(board)
    let a = card(.text, "Hütte am See\nAnzahlung", on: board, in: context, x: 10, y: 20)
    a.color = "sky"; a.locked = false; a.zIndex = 4
    let b = card(.text, "Zug", on: board, in: context, x: 300, y: 20)
    let keep = card(.text, "Bleibt", on: board, in: context, x: 600)
    let arrow = card(.arrow, "", on: board, in: context)
    arrow.fromCard = a.uid; arrow.toCard = b.uid
    try context.save()
    let ids = [a.uid, b.uid, arrow.uid]

    let item = try #require(Trash.add(cards: [a, b, arrow], from: board, in: context))
    #expect(item.title == "Hütte am See" && item.cardCount == 2 && item.originName == "Reise")
    for c in [a, b, arrow] { context.delete(c) }
    try context.save()
    #expect(board.cards.count == 1 && Trash.items(in: context).count == 1)

    let result = try #require(Trash.restore(item, in: context))
    try context.save()
    #expect(result == Trash.Restored(boardUID: board.uid, cards: 2, newBoard: false))
    #expect(Set(board.cards.map(\.uid)) == Set(ids + [keep.uid]))
    let back = try #require(CardHistory.card(a.uid, in: context))
    #expect(back.text == "Hütte am See\nAnzahlung" && back.color == "sky" && back.zIndex == 4 && back.x == 10)
    let line = try #require(CardHistory.card(arrow.uid, in: context))
    #expect(line.fromCard == a.uid && line.toCard == b.uid)
    #expect(try context.fetch(FetchDescriptor<TrashItem>()).isEmpty)
}

@MainActor
@Test("Fehlt das Board, kommen die Karten in ein neues Board mit dem alten Namen")
func restoresIntoNewBoard() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let other = Board(name: "Anderes", sortIndex: 0)
    let board = Board(name: "Garten", sortIndex: 1)
    context.insert(other); context.insert(board)
    let a = card(.text, "Beet", on: board, in: context)
    try context.save()
    let item = try #require(Trash.add(cards: [a], from: board, in: context))
    context.delete(a)
    context.delete(board)
    try context.save()
    let result = try #require(Trash.restore(item, in: context))
    try context.save()
    #expect(result.newBoard && result.cards == 1)
    let freshID = try #require(result.boardUID)
    let fresh = try #require(CardHistory.board(freshID, in: context))
    #expect(fresh.name == "Garten" && !fresh.isNested && fresh.sortIndex == 1 && fresh.cards.first?.text == "Beet")
}

@MainActor
@Test("Ein gelöschtes Board kommt mit Unterboards und allen Karten zurück")
func restoresBoardTree() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let first = Board(name: "Erstes", sortIndex: 0)
    let top = Board(name: "Projekt", sortIndex: 1)
    let sub = Board(name: "Ideen", sortIndex: 0)
    sub.isNested = true
    for b in [first, top, sub] { context.insert(b) }
    let link = card(.board, "", on: top, in: context)
    link.refBoard = sub.uid
    _ = card(.text, "Oben", on: top, in: context)
    _ = card(.text, "Innen", on: sub, in: context)
    try context.save()

    let item = try #require(Trash.add(board: top, in: context))
    #expect(item.title == "Projekt" && item.cardCount == 3)
    context.delete(sub); context.delete(top)
    try context.save()
    #expect(try context.fetch(FetchDescriptor<Board>()).count == 1)

    let result = try #require(Trash.restore(item, in: context))
    try context.save()
    #expect(result.boardUID == top.uid && result.cards == 3)
    let boards = try context.fetch(FetchDescriptor<Board>())
    let back = try #require(boards.first { $0.uid == top.uid })
    let inner = try #require(boards.first { $0.uid == sub.uid })
    #expect(!back.isNested && back.sortIndex == 1 && inner.isNested && inner.cards.first?.text == "Innen")
    #expect(BoardTree.children(of: back, in: context).map(\.uid) == [sub.uid])
    #expect(BoardTree.orphans(in: context).isEmpty)
}

@MainActor
@Test("Eine gelöschte Board-Karte bringt ihr Unterboard auch nach dem Aufräumen beim Start zurück")
func restoresBoardCardWithSubBoard() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let top = Board(name: "Projekt", sortIndex: 0)
    let sub = Board(name: "Ideen", sortIndex: 0)
    sub.isNested = true
    context.insert(top); context.insert(sub)
    let link = card(.board, "", on: top, in: context)
    link.refBoard = sub.uid
    _ = card(.text, "Innen", on: sub, in: context)
    try context.save()
    let item = try #require(Trash.add(cards: [link], from: top, in: context))
    #expect(item.title == "Unterboard")
    context.delete(link)
    try context.save()
    BoardTree.removeOrphans(in: context)  // wie beim nächsten Start
    try context.save()
    #expect(CardHistory.board(sub.uid, in: context) == nil)

    _ = try #require(Trash.restore(item, in: context))
    try context.save()
    let inner = try #require(CardHistory.board(sub.uid, in: context))
    #expect(inner.isNested && inner.cards.first?.text == "Innen")
    #expect(BoardTree.children(of: top, in: context).map(\.uid) == [sub.uid])
}

@MainActor
@Test("Nach ⌘Z verschwindet der Eintrag; Zurücklegen überschreibt nie Vorhandenes")
func undoneItemsDisappear() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "B", sortIndex: 0)
    context.insert(board)
    let a = card(.text, "Original", on: board, in: context)
    try context.save()
    let snapshot = CardSnapshot(a)
    let item = try #require(Trash.add(cards: [a], from: board, in: context))
    context.delete(a)
    try context.save()
    #expect(Trash.items(in: context).count == 1)
    // ⌘Z legt die Karte mit derselben ID wieder an und ändert sie danach.
    CardHistory.apply([snapshot.uid: snapshot], in: context)
    CardHistory.card(snapshot.uid, in: context)?.text = "Geändert"
    try context.save()
    #expect(Trash.items(in: context).isEmpty)
    let result = try #require(Trash.restore(item, in: context))
    #expect(result.cards == 0 && CardHistory.card(snapshot.uid, in: context)?.text == "Geändert")
}

@MainActor
@Test("Aufräumen entfernt nur Einträge älter als 30 Tage und zurückgeholte")
func purgesOldItems() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "B", sortIndex: 0)
    context.insert(board)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400
    let old = card(.text, "Alt", on: board, in: context)
    let young = card(.text, "Jung", on: board, in: context)
    let undone = card(.text, "Zurück", on: board, in: context)
    try context.save()
    Trash.add(cards: [old], from: board, in: context, now: now - 31 * day)
    Trash.add(cards: [young], from: board, in: context, now: now - 29 * day)
    Trash.add(cards: [undone], from: board, in: context, now: now)
    context.delete(old); context.delete(young)
    try context.save()
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    #expect(Trash.purge(now: now, calendar: utc, in: context) == 2)
    try context.save()
    #expect(Trash.items(in: context).map(\.title) == ["Jung"])
}

@MainActor
@Test("Bilder und Audio im Papierkorb zählen als benutzt")
func trashKeepsFiles() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "B", sortIndex: 0)
    context.insert(board)
    let image = card(.image, "", on: board, in: context)
    image.imageFile = "A.png"
    let sound = card(.audio, "Lied", on: board, in: context)
    sound.mediaFile = "B.mp3"
    try context.save()
    Trash.add(board: board, in: context)
    context.delete(board)
    try context.save()
    let files = Trash.referencedFiles(in: context)
    #expect(files.images == ["A.png"] && files.audio == ["B.mp3"])
    Trash.empty(in: context)
    try context.save()
    #expect(Trash.referencedFiles(in: context).images.isEmpty)
}

// MARK: Automatische Sicherung

@Test("Dateinamen der automatischen Sicherung und ihr Tag", arguments: [
    ("Automatische Sicherung 2026-12-01.pinnwerk-backup", true),
    ("Automatische Sicherung 2026-02-30.pinnwerk-backup", false),
    ("Automatische Sicherung 2026-12-1.pinnwerk-backup", false),
    ("Automatische Sicherung 2026-12-01 Kopie.pinnwerk-backup", false),
    ("Vor dem Ersetzen 2026-12-01 10-00-00.pinnwerk-backup", false),
    ("Pinnwerk-Sicherung 2026-12-01.pinnwerk-backup", false),
    ("Automatische Sicherung 2026-12-01.zip", false),
])
func autoBackupNames(name: String, isAuto: Bool) {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    #expect((AutoBackup.day(of: name, calendar: utc) != nil) == isAuto)
}

@Test("Fällig ist die Sicherung, solange es für heute keine gibt")
func autoBackupDue() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_795_953_600)  // 2026-11-29 12:00 UTC
    let today = AutoBackup.fileName(for: now, calendar: utc)
    #expect(today == "Automatische Sicherung 2026-11-29.pinnwerk-backup")
    #expect(AutoBackup.isDue(existing: [], now: now, calendar: utc))
    #expect(AutoBackup.isDue(existing: ["Automatische Sicherung 2026-11-28.pinnwerk-backup"], now: now, calendar: utc))
    #expect(!AutoBackup.isDue(existing: [today, "x.txt"], now: now, calendar: utc))
}

@Test("Aufräumen behält die neuesten 14 und rührt fremde Dateien nie an")
func autoBackupRetention() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let autos = (1...20).map { String(format: "Automatische Sicherung 2026-11-%02d.pinnwerk-backup", $0) }
    let foreign = ["Vor dem Ersetzen 2026-01-01 10-00-00.pinnwerk-backup", "Pinnwerk-Sicherung 2025-01-01.pinnwerk-backup",
                   "Datenbank vor Schema 7", "Notizen.txt"]
    let expired = AutoBackup.expired((autos + foreign).shuffled(), keep: 14, calendar: utc)
    #expect(Set(expired) == Set(autos.prefix(6)))
    #expect(AutoBackup.expired(autos.prefix(3).map { $0 }, keep: 14, calendar: utc).isEmpty)
}

@MainActor
@Test("Sicherung läuft einmal am Tag, räumt nur eigene alte Dateien auf und legt keinen Ordner auf fehlender Platte an")
func autoBackupRun() throws {
    let dir = try tempDir("Auto")
    defer { try? FileManager.default.removeItem(at: dir) }
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Reise", sortIndex: 0)
    context.insert(board)
    _ = card(.text, "Hütte", on: board, in: context)
    try context.save()
    let manifest = try Backup.manifest(from: context)
    let images = ImageStore(directory: dir.appending(path: "Images", directoryHint: .isDirectory))
    let folder = dir.appending(path: "Sicherungen", directoryHint: .isDirectory)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_795_953_600)

    // Alte automatische Sicherungen und eine fremde Datei liegen schon da.
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let olds = (1...14).map { String(format: "Automatische Sicherung 2026-10-%02d.pinnwerk-backup", $0) }
    for name in olds + ["Vor dem Ersetzen 2026-01-01 10-00-00.pinnwerk-backup"] {
        try Data("alt".utf8).write(to: folder.appending(path: name))
    }
    var discarded: [String] = []
    let first = AutoBackup.run(manifest, images: images, audio: nil, folder: folder, now: now, calendar: utc) {
        discarded.append($0.lastPathComponent); try? FileManager.default.removeItem(at: $0)
    }
    let written = folder.appending(path: "Automatische Sicherung 2026-11-29.pinnwerk-backup")
    #expect(first == .written(written))
    #expect(discarded == [olds[0]])
    #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Vor dem Ersetzen 2026-01-01 10-00-00.pinnwerk-backup").path))
    let opened = try Backup.open(written)
    defer { opened.discard() }
    #expect(opened.manifest.boards.first?.cards.first?.text == "Hütte")

    #expect(AutoBackup.run(manifest, images: images, audio: nil, folder: folder, now: now, calendar: utc) { _ in } == .notDue)
    #expect(AutoBackup.entries(in: folder).filter(\.isAutomatic).count == 14)

    // Externe Platte nicht angeschlossen: kein Ordner, keine Datei.
    let missing = dir.appending(path: "Volumes/Platte/Pinnwerk", directoryHint: .isDirectory)
    #expect(AutoBackup.run(manifest, images: images, audio: nil, folder: missing, now: now, calendar: utc) { _ in } == .folderMissing)
    #expect(!FileManager.default.fileExists(atPath: missing.deletingLastPathComponent().path))
}

@MainActor
@Test("Ist eine Karte des Eintrags wieder da, bleibt er verborgen; sind alle wieder weg, erscheint er")
func partlyBackStaysHidden() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "B", sortIndex: 0)
    context.insert(board)
    let a = card(.text, "A", on: board, in: context), b = card(.text, "B", on: board, in: context)
    try context.save()
    let snaps = [CardSnapshot(a), CardSnapshot(b)]
    Trash.add(cards: [a, b], from: board, in: context)
    context.delete(a); context.delete(b)
    try context.save()
    CardHistory.apply(Dictionary(uniqueKeysWithValues: snaps.map { ($0.uid, Optional($0)) }), in: context)  // ⌘Z
    try context.save()
    CardHistory.card(snaps[1].uid, in: context).map(context.delete)  // B ausschneiden
    try context.save()
    #expect(Trash.items(in: context).isEmpty)
    CardHistory.card(snaps[0].uid, in: context).map(context.delete)  // ⌘⇧Z o. Ä.: alle wieder weg
    try context.save()
    #expect(Trash.items(in: context).count == 1)
}
