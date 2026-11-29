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
            case .image: return nil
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

    private static func copies(_ cards: [CardSnapshot], dx: Double, dy: Double, boardUID: UUID,
                               frontZ: Int, now: Date) -> [CardSnapshot] {
        cards.sorted { $0.zIndex < $1.zIndex }.enumerated().map { index, original in
            var copy = original
            copy.uid = UUID()
            copy.boardUID = boardUID
            copy.x += dx
            copy.y += dy
            copy.zIndex = frontZ + index
            copy.createdAt = now
            copy.modifiedAt = now
            return copy
        }
    }

    public static func union(_ cards: [CardSnapshot]) -> CGRect? {
        guard let first = cards.first else { return nil }
        return cards.dropFirst().reduce(first.rect) { $0.union($1.rect) }
    }
}
