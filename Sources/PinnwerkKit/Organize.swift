import CoreGraphics
import Foundation
import SwiftData

/// Spalten (S-035): Karten in einer Spalte liegen untereinander, so breit wie die Spalte.
/// Die Lage der Karten wird nach jeder Änderung neu berechnet und in die Karten geschrieben,
/// damit Treffer, Auswahl und Sicherung ohne Sonderfall funktionieren.
public enum ColumnLayout {
    public static let defaultWidth = 260.0
    public static let headerHeight = 40.0
    public static let padding = 10.0
    public static let gap = 8.0
    /// Höhe des Bereichs für Karten, solange die Spalte leer ist („Karten hierher ziehen“).
    public static let emptyBodyHeight = 64.0
    public static let minWidth = 160.0

    public struct Member: Sendable, Equatable {
        public var id: UUID
        public var height: Double
        /// Bildkarten: Höhe geteilt durch Breite, damit das Bild nicht verzerrt.
        public var aspect: Double?
        public init(id: UUID, height: Double, aspect: Double? = nil) {
            self.id = id
            self.height = height
            self.aspect = aspect
        }
    }

    public struct Result: Sendable, Equatable {
        public var rects: [UUID: CGRect]
        public var height: Double
    }

    public static func memberWidth(columnWidth: Double) -> Double {
        max(CardGeometry.minWidth, columnWidth - 2 * padding)
    }

    /// Lage aller Karten der Spalte in ihrer Reihenfolge und die neue Höhe der Spalte.
    public static func layout(column: CGRect, members: [Member]) -> Result {
        let width = memberWidth(columnWidth: column.width)
        var y = column.minY + headerHeight
        var rects: [UUID: CGRect] = [:]
        for (index, member) in members.enumerated() {
            if index > 0 { y += gap }
            let height = member.aspect.map { max(CardGeometry.minHeight, width * $0) }
                ?? max(CardGeometry.minHeight, member.height)
            rects[member.id] = CGRect(x: column.minX + padding, y: y, width: width, height: height)
            y += height
        }
        let body = members.isEmpty ? emptyBodyHeight : y - column.minY - headerHeight
        return Result(rects: rects, height: headerHeight + body + padding)
    }

    /// An welcher Stelle eine Karte eingefügt wird, die an Höhe `y` losgelassen wird.
    /// `memberRects` sind die übrigen Karten der Spalte in ihrer Reihenfolge.
    public static func insertionIndex(at y: Double, memberRects: [CGRect]) -> Int {
        memberRects.firstIndex { y < $0.midY } ?? memberRects.count
    }

    /// Höhe der Einfügelinie für `index`.
    public static func insertionY(index: Int, column: CGRect, memberRects: [CGRect]) -> Double {
        if memberRects.isEmpty { return column.minY + headerHeight + emptyBodyHeight / 2 }
        if index == 0 { return memberRects[0].minY - gap / 2 }
        if index >= memberRects.count { return memberRects[memberRects.count - 1].maxY + gap / 2 }
        return (memberRects[index - 1].maxY + memberRects[index].minY) / 2
    }
}

/// Nach vorne und nach hinten (S-037).
public enum ZOrder {
    public enum Action: Sendable { case forward, backward, front, back }

    /// Neue zIndex-Werte für alle Karten. Ausgewählte Karten behalten ihre Reihenfolge untereinander.
    public static func reordered(_ items: [CardGeometry.Item], selected: Set<UUID>, _ action: Action) -> [UUID: Int] {
        var list = items.sorted { ($0.z, $0.id.uuidString) < ($1.z, $1.id.uuidString) }.map(\.id)
        switch action {
        case .front:
            list = list.filter { !selected.contains($0) } + list.filter { selected.contains($0) }
        case .back:
            list = list.filter { selected.contains($0) } + list.filter { !selected.contains($0) }
        case .forward:
            var i = list.count - 2
            while i >= 0 {
                if selected.contains(list[i]) && !selected.contains(list[i + 1]) { list.swapAt(i, i + 1) }
                i -= 1
            }
        case .backward:
            var i = 1
            while i < list.count {
                if selected.contains(list[i]) && !selected.contains(list[i - 1]) { list.swapAt(i, i - 1) }
                i += 1
            }
        }
        var result: [UUID: Int] = [:]
        for (index, id) in list.enumerated() { result[id] = index }
        return result
    }
}

/// Boards in Boards (S-032). Das übergeordnete Board ergibt sich aus der Board-Karte, die auf
/// ein Board zeigt. Dadurch gehen Widerrufen, Verschieben und Sicherung ohne eigene Buchführung.
public enum BoardTree {
    static func live(_ card: Card) -> Bool { !card.isDeleted && card.modelContext != nil }

    /// Board-Karten auf `board`, in Leserichtung.
    public static func boardCards(on board: Board) -> [Card] {
        board.cards.filter { live($0) && $0.kind == .board && $0.refBoard != nil }
            .sorted { ($0.inInbox ? 1 : 0, $0.y, $0.x) < ($1.inInbox ? 1 : 0, $1.y, $1.x) }
    }

    /// Unterboards von `board` in der Reihenfolge ihrer Karten.
    public static func children(of board: Board, in context: ModelContext) -> [Board] {
        boardCards(on: board).compactMap { card in card.refBoard.flatMap { CardHistory.board($0, in: context) } }
            .filter { $0.isNested && $0.uid != board.uid }
    }

    /// Alle Board-Karten der Datenbank.
    static func allBoardCards(in context: ModelContext) -> [Card] {
        let raw = CardKind.board.rawValue
        let cards = (try? context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.kindRaw == raw }))) ?? []
        return cards.filter(live)
    }

    /// Das Board, auf dem die Board-Karte von `board` liegt; nil für Boards oben in der Seitenleiste.
    public static func parent(of board: Board, in context: ModelContext) -> Board? {
        guard board.isNested else { return nil }
        let id = board.uid
        return allBoardCards(in: context).first { $0.refBoard == id && $0.board?.uid != id }?.board
    }

    /// Weg von oben bis zu `board` (einschließlich). Schutz gegen Kreise.
    public static func path(to board: Board, in context: ModelContext) -> [Board] {
        var result = [board]
        var seen: Set<UUID> = [board.uid]
        var current = board
        while let up = parent(of: current, in: context), !seen.contains(up.uid) {
            result.insert(up, at: 0)
            seen.insert(up.uid)
            current = up
        }
        return result
    }

    /// Alle Unterboards, auch tiefer verschachtelte.
    public static func descendants(of board: Board, in context: ModelContext) -> [Board] {
        var result: [Board] = []
        var seen: Set<UUID> = [board.uid]
        var queue = [board]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            for child in children(of: next, in: context) where !seen.contains(child.uid) {
                seen.insert(child.uid)
                result.append(child)
                queue.append(child)
            }
        }
        return result
    }

    /// Ist `board` gleich `other` oder liegt es darin? Verhindert, dass ein Board in sich selbst landet.
    public static func contains(_ board: Board, _ other: Board, in context: ModelContext) -> Bool {
        board.uid == other.uid || descendants(of: board, in: context).contains { $0.uid == other.uid }
    }

    /// Unterboards, auf die keine Board-Karte mehr zeigt (Karte gelöscht). Beim Start aufgeräumt.
    public static func orphans(in context: ModelContext) -> [Board] {
        let referenced = Set(allBoardCards(in: context).compactMap(\.refBoard))
        let boards = (try? context.fetch(FetchDescriptor<Board>())) ?? []
        return boards.filter { $0.isNested && !$0.isDeleted && !referenced.contains($0.uid) }
    }

    /// Verwaiste Unterboards samt Inhalt löschen, bis keine mehr übrig sind (auch tiefer liegende).
    @discardableResult
    public static func removeOrphans(in context: ModelContext) -> Int {
        var removed = 0
        for _ in 0..<64 {
            let list = orphans(in: context)
            if list.isEmpty { break }
            for board in list { context.delete(board) }
            removed += list.count
            try? context.save()
        }
        return removed
    }

    /// Zahl der Karten auf einem Board (für „12 Karten“ auf der Board-Karte), ohne Pfeile und Striche.
    public static func cardCount(of board: Board) -> Int {
        board.cards.filter { live($0) && $0.kind != .arrow && $0.kind != .stroke }.count
    }
}
