import CoreGraphics
import Foundation
import SwiftData

/// Eine Karte als einfacher Wert: für Widerrufen (S-022), Kopieren und Duplizieren
/// (S-023, S-024). Enthält alles, was eine Karte ausmacht, auch ihr Board.
public struct CardSnapshot: Codable, Equatable, Sendable {
    public var uid: UUID
    public var boardUID: UUID?
    public var kindRaw: String
    public var x, y, width, height: Double
    public var zIndex: Int
    public var text: String
    public var linkURL: String
    public var linkTitle: String
    public var imageFile: String
    public var createdAt: Date
    public var modifiedAt: Date
    /// Ab Schema 2 (Phase 9). Fehlen sie in einer älteren Sicherung, gelten die Standardwerte.
    public var refBoard: UUID? = nil
    public var columnUID: UUID? = nil
    public var order: Int = 0
    public var inInbox: Bool = false
    public var locked: Bool = false
    /// Ab Schema 3 (Phase 10): Farbe und die Enden eines Pfeils.
    public var color: String = ""
    public var fromCard: UUID? = nil
    public var toCard: UUID? = nil
    /// Ab Schema 4 (Phase 10b): Stift und Punkte eines Strichs.
    public var pen: String = ""
    public var ink: Data = Data()
    /// Ab Schema 5 (Phase 10c): Audiodatei, Dauer, Künstler.
    public var mediaFile: String = ""
    public var duration: Double = 0
    public var artist: String = ""
    /// Ab Schema 6 (Phase 11): Aufgaben, Farbwert, Farbformat.
    public var items: Data = Data()
    public var swatch: String = ""
    public var swatchFormat: String = ""
    /// Ab Schema 8: Schriftart und Form (S-060, S-061).
    public var font: String = ""
    public var shape: String = ""

    public init(_ card: Card) {
        uid = card.uid
        boardUID = card.board?.uid
        kindRaw = card.kindRaw
        x = card.x
        y = card.y
        width = card.width
        height = card.height
        zIndex = card.zIndex
        text = card.text
        linkURL = card.linkURL
        linkTitle = card.linkTitle
        imageFile = card.imageFile
        createdAt = card.createdAt
        modifiedAt = card.modifiedAt
        refBoard = card.refBoard
        columnUID = card.columnUID
        order = card.order
        inInbox = card.inInbox
        locked = card.locked
        color = card.color
        fromCard = card.fromCard
        toCard = card.toCard
        pen = card.pen
        ink = card.ink
        mediaFile = card.mediaFile
        duration = card.duration
        artist = card.artist
        items = card.items
        swatch = card.swatch
        swatchFormat = card.swatchFormat
        font = card.font
        shape = card.shape
    }

    /// Liest auch Karten aus Sicherungen und der Zwischenablage von Version 1, ohne die neuen Felder.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = try c.decode(UUID.self, forKey: .uid)
        boardUID = try c.decodeIfPresent(UUID.self, forKey: .boardUID)
        kindRaw = try c.decode(String.self, forKey: .kindRaw)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        zIndex = try c.decode(Int.self, forKey: .zIndex)
        text = try c.decode(String.self, forKey: .text)
        linkURL = try c.decode(String.self, forKey: .linkURL)
        linkTitle = try c.decode(String.self, forKey: .linkTitle)
        imageFile = try c.decode(String.self, forKey: .imageFile)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        modifiedAt = try c.decode(Date.self, forKey: .modifiedAt)
        refBoard = try c.decodeIfPresent(UUID.self, forKey: .refBoard)
        columnUID = try c.decodeIfPresent(UUID.self, forKey: .columnUID)
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        inInbox = try c.decodeIfPresent(Bool.self, forKey: .inInbox) ?? false
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        fromCard = try c.decodeIfPresent(UUID.self, forKey: .fromCard)
        toCard = try c.decodeIfPresent(UUID.self, forKey: .toCard)
        pen = try c.decodeIfPresent(String.self, forKey: .pen) ?? ""
        ink = try c.decodeIfPresent(Data.self, forKey: .ink) ?? Data()
        mediaFile = try c.decodeIfPresent(String.self, forKey: .mediaFile) ?? ""
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        items = try c.decodeIfPresent(Data.self, forKey: .items) ?? Data()
        swatch = try c.decodeIfPresent(String.self, forKey: .swatch) ?? ""
        swatchFormat = try c.decodeIfPresent(String.self, forKey: .swatchFormat) ?? ""
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? ""
        shape = try c.decodeIfPresent(String.self, forKey: .shape) ?? ""
    }

    public var kind: CardKind { CardKind(rawValue: kindRaw) ?? .text }
    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// Überträgt alle Werte außer der ID und dem Board auf eine Karte.
    public func write(to card: Card) {
        card.kindRaw = kindRaw
        card.x = x
        card.y = y
        card.width = width
        card.height = height
        card.zIndex = zIndex
        card.text = text
        card.linkURL = linkURL
        card.linkTitle = linkTitle
        card.imageFile = imageFile
        card.createdAt = createdAt
        card.modifiedAt = modifiedAt
        if card.refBoard != refBoard { card.refBoard = refBoard }
        if card.columnUID != columnUID { card.columnUID = columnUID }
        if card.order != order { card.order = order }
        if card.inInbox != inInbox { card.inInbox = inInbox }
        if card.locked != locked { card.locked = locked }
        if card.color != color { card.color = color }
        if card.fromCard != fromCard { card.fromCard = fromCard }
        if card.toCard != toCard { card.toCard = toCard }
        if card.pen != pen { card.pen = pen }
        if card.ink != ink { card.ink = ink }
        if card.mediaFile != mediaFile { card.mediaFile = mediaFile }
        if card.duration != duration { card.duration = duration }
        if card.artist != artist { card.artist = artist }
        if card.items != items { card.items = items }
        if card.swatch != swatch { card.swatch = swatch }
        if card.swatchFormat != swatchFormat { card.swatchFormat = swatchFormat }
        if card.font != font { card.font = font }
        if card.shape != shape { card.shape = shape }
    }
}

/// Ein Schritt zum Widerrufen: wie die betroffenen Karten vorher und nachher aussahen.
/// `nil` heißt: Die Karte gibt es in diesem Zustand nicht (angelegt bzw. gelöscht).
public struct CardStep: Sendable {
    public var name: String
    public var before: [UUID: CardSnapshot?]
    public var after: [UUID: CardSnapshot?]

    public init(name: String, before: [UUID: CardSnapshot?], after: [UUID: CardSnapshot?]) {
        self.name = name
        self.before = before
        self.after = after
    }

    /// Ein Schritt, der nichts ändert, kommt nicht in die Liste zum Widerrufen.
    public var isEmpty: Bool { before == after }
}

public enum CardHistory {
    /// Stellt einen Zustand her: legt fehlende Karten wieder an, löscht Karten, die es nicht
    /// geben soll, und setzt die Werte der übrigen zurück. Gibt die Boards zurück, deren
    /// Karten sich geändert haben. Bilddateien bleiben unberührt (sie werden erst beim
    /// nächsten Start aufgeräumt, wenn keine Karte mehr auf sie zeigt).
    @discardableResult
    public static func apply(_ state: [UUID: CardSnapshot?], in context: ModelContext) -> Set<UUID> {
        var boards = Set<UUID>()
        for (id, snapshot) in state {
            let existing = card(id, in: context)
            if let snapshot {
                guard let boardID = snapshot.boardUID, let board = board(boardID, in: context) else { continue }
                let target = existing ?? {
                    let card = Card(kind: snapshot.kind, x: snapshot.x, y: snapshot.y)
                    card.uid = id
                    context.insert(card)
                    return card
                }()
                snapshot.write(to: target)
                if target.board?.uid != boardID { target.board = board }
                boards.insert(boardID)
            } else if let existing {
                if let boardID = existing.board?.uid { boards.insert(boardID) }
                context.delete(existing)
            }
        }
        return boards
    }

    public static func card(_ id: UUID, in context: ModelContext) -> Card? {
        var descriptor = FetchDescriptor<Card>(predicate: #Predicate { $0.uid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    public static func board(_ id: UUID, in context: ModelContext) -> Board? {
        var descriptor = FetchDescriptor<Board>(predicate: #Predicate { $0.uid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

/// Karten in der Zwischenablage (S-023) und beim Duplizieren (S-024).
public enum CardClipboard {
    /// Eigener Typ in der Zwischenablage, damit Pinnwerk seine Karten vollständig wiedererkennt.
    public static let typeIdentifier = "com.danielhengst.pinnwerk.cards"

    public struct Payload: Codable, Equatable, Sendable {
        public var cards: [CardSnapshot]
        /// Volle Pfade der Bilddateien, damit beim Einsetzen eigene Kopien entstehen.
        public var imagePaths: [String: String]
        public init(cards: [CardSnapshot], imagePaths: [String: String]) {
            self.cards = cards
            self.imagePaths = imagePaths
        }
    }

    public static func encode(_ payload: Payload) -> Data? { try? JSONEncoder().encode(payload) }
    public static func decode(_ data: Data) -> Payload? { try? JSONDecoder().decode(Payload.self, from: data) }

    /// Reiner Text für andere Apps: Text der Textkarten, bei Links Titel und Adresse.
    public static func plainText(_ cards: [CardSnapshot]) -> String {
        cards.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.compactMap { card -> String? in
            switch card.kind {
            case .text: return card.text
            case .link:
                let title = card.linkTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                return title.isEmpty ? card.linkURL : "\(title)\n\(card.linkURL)"
            case .column, .board, .shape, .sticker, .frame, .table, .timeline: return card.text.isEmpty ? nil : card.text
            case .kanban: return card.text.replacingOccurrences(of: "# ", with: "")
            case .audio: return card.artist.isEmpty ? card.text : "\(card.text) – \(card.artist)"
            case .tasks:
                let lines = TaskList.decode(card.items).map { "\($0.done ? "☑" : "☐") \($0.text)" }
                return lines.isEmpty ? nil : lines.joined(separator: "\n")
            case .swatch:
                let value = SwatchColor(hex: card.swatch)?.text(SwatchFormat.named(card.swatchFormat)) ?? card.swatch
                return card.text.isEmpty ? value : "\(card.text) \(value)"
            case .image, .shortcut, .arrow, .stroke: return nil
            }
        }.joined(separator: "\n\n")
    }

    /// Neue Karten aus Vorlagen: neue IDs, Board `boardUID`, Abstände zueinander bleiben,
    /// die Gruppe liegt mittig um `center` und vor allen Karten ab `frontZ`.
    public static func placed(_ cards: [CardSnapshot], centeredAt center: CGPoint, boardUID: UUID,
                              frontZ: Int, now: Date = .now) -> [CardSnapshot] {
        guard let bounds = union(cards) else { return [] }
        return copies(cards, dx: center.x - bounds.midX, dy: center.y - bounds.midY,
                      boardUID: boardUID, frontZ: frontZ, now: now)
    }

    /// Duplizieren: Kopien 20 Punkte nach rechts unten versetzt (S-024).
    public static let duplicateOffset = 20.0

    public static func duplicated(_ cards: [CardSnapshot], boardUID: UUID, frontZ: Int, now: Date = .now) -> [CardSnapshot] {
        copies(cards, dx: duplicateOffset, dy: duplicateOffset, boardUID: boardUID, frontZ: frontZ, now: now)
    }

    /// ⌥-Ziehen (S-038): Kopien um einen beliebigen Versatz.
    public static func offsetCopies(_ cards: [CardSnapshot], dx: Double, dy: Double, boardUID: UUID,
                                    frontZ: Int, now: Date = .now) -> [CardSnapshot] {
        copies(cards, dx: dx, dy: dy, boardUID: boardUID, frontZ: frontZ, now: now)
    }

    /// Kopien bekommen neue IDs. Karten in einer mitkopierten Spalte stecken in der Kopie der
    /// Spalte, sonst liegen sie frei. Ein Unterboard gehört genau einer Board-Karte; Kopien
    /// davon werden darum Verknüpfungen zum selben Board (S-033). Nichts landet im Fach „Unsortiert“.
    /// Pfeile kommen nur mit, wenn beide Karten mitkommen, und zeigen dann auf die Kopien (S-041).
    private static func copies(_ cards: [CardSnapshot], dx: Double, dy: Double, boardUID: UUID,
                               frontZ: Int, now: Date) -> [CardSnapshot] {
        var newIDs: [UUID: UUID] = [:]
        for card in cards { newIDs[card.uid] = UUID() }
        let cards = cards.filter { card in
            guard card.kind == .arrow else { return true }
            guard let from = card.fromCard, let to = card.toCard else { return false }
            return newIDs[from] != nil && newIDs[to] != nil && from != to
        }
        return cards.sorted { $0.zIndex < $1.zIndex }.enumerated().map { index, original in
            var copy = original
            copy.uid = newIDs[original.uid]!
            copy.boardUID = boardUID
            copy.x += dx
            copy.y += dy
            copy.zIndex = frontZ + index
            copy.createdAt = now
            copy.modifiedAt = now
            copy.columnUID = original.columnUID.flatMap { newIDs[$0] }
            copy.inInbox = false
            if copy.kind == .board { copy.kindRaw = CardKind.shortcut.rawValue }
            copy.fromCard = original.fromCard.flatMap { newIDs[$0] }
            copy.toCard = original.toCard.flatMap { newIDs[$0] }
            return copy
        }
    }

    /// Umriss aller Karten; Pfeile zählen nicht, sie haben keine eigene Fläche.
    public static func union(_ cards: [CardSnapshot]) -> CGRect? {
        let cards = cards.filter { $0.kind != .arrow }
        guard let first = cards.first else { return nil }
        return cards.dropFirst().reduce(first.rect) { $0.union($1.rect) }
    }
}
