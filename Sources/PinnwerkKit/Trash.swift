import Foundation
import SwiftData

/// Papierkorb (S-054, S-055): Gelöschte Karten und Boards bleiben 30 Tage lang erhalten und
/// lassen sich zurückholen.
///
/// Ein Eintrag speichert die Karten bzw. das Board samt Unterboards als JSON, im selben Aufbau
/// wie die Sicherung (CardSnapshot, Backup.BoardRecord). Bild- und Audiodateien bleiben im
/// App-Ordner liegen, solange ein Eintrag auf sie zeigt.
///
/// Widerrufen (⌘Z) holt gelöschte Karten mit ihren IDs zurück. Ein Eintrag, dessen Inhalt
/// wieder da ist, zeigt die Liste nicht mehr; beim nächsten Start wird er entfernt.
public enum Trash {
    public static let keepDays = 30

    public enum Kind: String, Sendable { case board, cards }

    public struct Payload: Codable, Equatable, Sendable {
        public var version = 1
        /// Bei einem Board: das Board selbst zuerst, dann seine Unterboards. Bei Karten: die
        /// Unterboards gelöschter Board-Karten, damit sie auch nach einem Neustart zurückkommen.
        public var boards: [Backup.BoardRecord]
        public var cards: [CardSnapshot]

        public init(boards: [Backup.BoardRecord], cards: [CardSnapshot]) {
            self.boards = boards
            self.cards = cards
        }
    }

    public static func payload(of item: TrashItem) -> Payload? {
        try? JSONDecoder().decode(Payload.self, from: item.payload)
    }

    public static func kind(of item: TrashItem) -> Kind { Kind(rawValue: item.kindRaw) ?? .cards }

    // MARK: Hineinlegen

    /// Karten, die gerade gelöscht werden, in den Papierkorb legen. Aufrufen, solange die Karten
    /// und ihre Unterboards noch in der Datenbank sind. Gibt nil zurück, wenn nichts zu merken ist.
    @discardableResult
    public static func add(cards: [Card], from board: Board?, in context: ModelContext, now: Date = .now) -> TrashItem? {
        let live = cards.filter { !$0.isDeleted }
        guard !live.isEmpty else { return nil }
        var seen = Set<UUID>()
        var boards: [Backup.BoardRecord] = []
        for card in live where card.kind == .board {
            guard let id = card.refBoard, let sub = CardHistory.board(id, in: context), sub.isNested else { continue }
            for b in [sub] + BoardTree.descendants(of: sub, in: context) where seen.insert(b.uid).inserted {
                boards.append(Backup.BoardRecord(b))
            }
        }
        let snapshots = live.map(CardSnapshot.init).sorted { ($0.zIndex, $0.uid.uuidString) < ($1.zIndex, $1.uid.uuidString) }
        let item = TrashItem()
        item.deletedAt = now
        item.kindRaw = Kind.cards.rawValue
        item.title = title(for: snapshots)
        item.originBoard = board?.uid
        item.originName = board?.name ?? ""
        item.cardCount = snapshots.filter { $0.kind != .arrow }.count
        guard let data = try? JSONEncoder().encode(Payload(boards: boards, cards: snapshots)) else { return nil }
        item.payload = data
        context.insert(item)
        return item
    }

    /// Ein Board samt Unterboards in den Papierkorb legen, bevor es gelöscht wird.
    @discardableResult
    public static func add(board: Board, in context: ModelContext, now: Date = .now) -> TrashItem? {
        let all = [board] + BoardTree.descendants(of: board, in: context)
        let records = all.map(Backup.BoardRecord.init)
        let item = TrashItem()
        item.deletedAt = now
        item.kindRaw = Kind.board.rawValue
        item.title = board.name
        item.originName = board.name
        item.cardCount = records.reduce(0) { $0 + $1.cards.filter { $0.kind != .arrow }.count }
        guard let data = try? JSONEncoder().encode(Payload(boards: records, cards: [])) else { return nil }
        item.payload = data
        context.insert(item)
        return item
    }

    /// Kurzer Name für die Liste: die erste Textzeile, sonst die Kartenart.
    static func title(for cards: [CardSnapshot]) -> String {
        let ordered = cards.filter { $0.kind != .arrow }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        for card in ordered {
            let raw: String
            switch card.kind {
            case .link: raw = card.linkTitle.isEmpty ? card.linkURL : card.linkTitle
            case .tasks: raw = TaskList.decode(card.items).first?.text ?? ""
            case .kanban: raw = ""
            case .table: raw = card.text.replacingOccurrences(of: "\t", with: " · ")
            default: raw = card.text
            }
            let line = raw.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if !line.isEmpty { return line.count > 60 ? String(line.prefix(59)) + "…" : line }
        }
        return ordered.first.map { kindName($0.kind) } ?? (cards.isEmpty ? "" : "Pfeil")
    }

    public static func kindName(_ kind: CardKind) -> String {
        switch kind {
        case .text: "Textkarte"
        case .image: "Bild"
        case .link: "Link"
        case .board: "Unterboard"
        case .shortcut: "Verknüpfung"
        case .column: "Spalte"
        case .arrow: "Pfeil"
        case .stroke: "Zeichnung"
        case .audio: "Audio"
        case .tasks: "Aufgabenliste"
        case .swatch: "Farbkarte"
        case .sticker: "Sticker"
        case .shape: "Form"
        case .frame: "Rahmen"
        case .table: "Tabelle"
        case .timeline: "Zeitstrahl"
        case .kanban: "Kanban"
        }
    }

    // MARK: Lesen

    /// Alle Einträge, die neuesten zuerst, ohne solche, deren Inhalt schon wieder da ist.
    public static func items(in context: ModelContext) -> [TrashItem] {
        let all = (try? context.fetch(FetchDescriptor<TrashItem>(sortBy: [SortDescriptor(\.deletedAt, order: .reverse)]))) ?? []
        let ids = existingIDs(in: context)
        return all.filter { !$0.isDeleted && !isBack($0, ids: ids) }
    }

    struct ExistingIDs {
        var boards: Set<UUID>
        var cards: Set<UUID>
    }

    static func existingIDs(in context: ModelContext) -> ExistingIDs {
        let boards = (try? context.fetch(FetchDescriptor<Board>())) ?? []
        let cards = (try? context.fetch(FetchDescriptor<Card>())) ?? []
        return ExistingIDs(boards: Set(boards.filter { !$0.isDeleted }.map(\.uid)),
                           cards: Set(cards.filter { !$0.isDeleted }.map(\.uid)))
    }

    /// Ist der Inhalt wieder da (z. B. nach ⌘Z)? Bei Karten genügt eine: Wer danach einen Teil
    /// ausschneidet, soll den alten Eintrag nicht wieder in der Liste sehen. Löscht ⌘⇧Z (Wiederholen)
    /// alle Karten erneut, erscheint der Eintrag wieder.
    static func isBack(_ item: TrashItem, ids: ExistingIDs) -> Bool {
        guard let payload = payload(of: item) else { return false }
        switch kind(of: item) {
        case .board: return payload.boards.first.map { ids.boards.contains($0.uid) } ?? true
        case .cards: return payload.cards.contains { ids.cards.contains($0.uid) }
        }
    }

    /// Wann der Eintrag endgültig verschwindet.
    public static func expiry(of item: TrashItem, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: keepDays, to: item.deletedAt) ?? item.deletedAt
    }

    /// Bild- und Audiodateien, auf die Einträge zeigen. Sie dürfen nicht aufgeräumt werden.
    public static func referencedFiles(in context: ModelContext) -> (images: Set<String>, audio: Set<String>) {
        let all = (try? context.fetch(FetchDescriptor<TrashItem>())) ?? []
        var images = Set<String>(), audio = Set<String>()
        for item in all {
            guard let payload = payload(of: item) else { continue }
            for board in payload.boards where !board.backgroundImage.isEmpty { images.insert(board.backgroundImage) }
            for card in payload.cards + payload.boards.flatMap(\.cards) {
                if !card.imageFile.isEmpty { images.insert(card.imageFile) }
                if !card.mediaFile.isEmpty { audio.insert(card.mediaFile) }
            }
        }
        return (images, audio)
    }

    // MARK: Aufräumen

    /// Beim Start: Einträge älter als 30 Tage und solche, deren Inhalt wieder da ist, entfernen.
    /// Einträge, die sich nicht lesen lassen, bleiben bis zum Ablauf (nichts vorschnell löschen).
    @discardableResult
    public static func purge(now: Date = .now, calendar: Calendar = .current, in context: ModelContext) -> Int {
        let all = (try? context.fetch(FetchDescriptor<TrashItem>())) ?? []
        let ids = existingIDs(in: context)
        var removed = 0
        for item in all where expiry(of: item, calendar: calendar) <= now || isBack(item, ids: ids) {
            context.delete(item)
            removed += 1
        }
        return removed
    }

    // MARK: Zurücklegen

    public struct Restored: Equatable, Sendable {
        /// Das Board, das jetzt den Inhalt zeigt (zum Öffnen).
        public var boardUID: UUID?
        public var cards: Int
        /// Das ursprüngliche Board gab es nicht mehr; die Karten liegen in einem neuen Board.
        public var newBoard: Bool
    }

    /// Holt den Inhalt zurück und entfernt den Eintrag. Vorhandenes wird nie überschrieben:
    /// Karten und Boards, deren ID es schon gibt, werden übersprungen.
    /// Speichert nicht; der Aufrufer speichert.
    public static func restore(_ item: TrashItem, in context: ModelContext) -> Restored? {
        guard let payload = payload(of: item) else { return nil }
        var ids = existingIDs(in: context)
        let result: Restored
        switch kind(of: item) {
        case .board:
            guard let root = payload.boards.first else { return nil }
            var count = 0
            for record in payload.boards where !ids.boards.contains(record.uid) {
                let board = insert(record, in: context)
                ids.boards.insert(board.uid)
                if record.uid == root.uid {
                    // Zeigt keine Board-Karte mehr darauf, kommt es oben in die Seitenleiste.
                    let pointed = BoardTree.allBoardCards(in: context).contains { $0.refBoard == root.uid }
                    board.isNested = record.isNested && pointed
                    if !board.isNested { board.sortIndex = nextTopIndex(in: context, excluding: board.uid) }
                }
                count += insertCards(record.cards, into: board, ids: &ids, in: context)
            }
            result = Restored(boardUID: root.uid, cards: count, newBoard: false)
        case .cards:
            var target = item.originBoard.flatMap { CardHistory.board($0, in: context) }
            let created = target == nil
            if target == nil {
                let name = item.originName.isEmpty ? "Wiederhergestellt" : item.originName
                let board = Board(name: name, sortIndex: nextTopIndex(in: context, excluding: nil))
                context.insert(board)
                ids.boards.insert(board.uid)
                target = board
            }
            // Unterboards gelöschter Board-Karten zuerst, damit die Karten auf sie zeigen können.
            for record in payload.boards where !ids.boards.contains(record.uid) {
                let board = insert(record, in: context)
                ids.boards.insert(board.uid)
                _ = insertCards(record.cards, into: board, ids: &ids, in: context)
            }
            let count = insertCards(payload.cards, into: target!, ids: &ids, in: context)
            result = Restored(boardUID: target!.uid, cards: count, newBoard: created)
        }
        context.delete(item)
        return result
    }

    /// Endgültig löschen (ein Eintrag oder alle). Die Dateien räumt der nächste Start auf.
    public static func delete(_ item: TrashItem, in context: ModelContext) { context.delete(item) }

    public static func empty(in context: ModelContext) {
        for item in (try? context.fetch(FetchDescriptor<TrashItem>())) ?? [] { context.delete(item) }
    }

    static func nextTopIndex(in context: ModelContext, excluding id: UUID?) -> Int {
        let boards = (try? context.fetch(FetchDescriptor<Board>())) ?? []
        return (boards.filter { !$0.isNested && !$0.isDeleted && $0.uid != id }.map(\.sortIndex).max() ?? -1) + 1
    }

    static func insert(_ record: Backup.BoardRecord, in context: ModelContext) -> Board {
        let board = Board(name: record.name, sortIndex: record.sortIndex)
        board.uid = record.uid
        board.isNested = record.isNested
        board.color = record.color
        board.symbol = record.symbol
        board.background = record.background
        board.backgroundColor = record.backgroundColor
        board.backgroundImage = record.backgroundImage
        board.createdAt = record.createdAt
        board.viewportX = record.viewportX
        board.viewportY = record.viewportY
        board.zoom = record.zoom
        context.insert(board)
        return board
    }

    /// Karten mit ihren IDs anlegen. Pfeile ohne beide Enden und Verweise auf fehlende
    /// Spalten fallen weg. Gibt die Zahl der angelegten Karten (ohne Pfeile) zurück.
    static func insertCards(_ snapshots: [CardSnapshot], into board: Board, ids: inout ExistingIDs, in context: ModelContext) -> Int {
        let fresh = snapshots.filter { !ids.cards.contains($0.uid) }
        let known = ids.cards.union(fresh.map(\.uid))
        var count = 0
        for snapshot in fresh {
            if snapshot.kind == .arrow {
                guard let from = snapshot.fromCard, let to = snapshot.toCard, known.contains(from), known.contains(to) else { continue }
            }
            let card = Card(kind: snapshot.kind, x: snapshot.x, y: snapshot.y)
            snapshot.write(to: card)
            card.uid = snapshot.uid
            if let column = card.columnUID, !known.contains(column) { card.columnUID = nil }
            context.insert(card)
            card.board = board
            ids.cards.insert(card.uid)
            if snapshot.kind != .arrow { count += 1 }
        }
        return count
    }
}
