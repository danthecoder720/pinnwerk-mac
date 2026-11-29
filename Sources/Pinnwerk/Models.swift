import Foundation
import SwiftData
import PinnwerkKit

/// Zustand, den Menüs, Symbolleiste und Ansichten teilen.
@Observable
final class AppModel {
    let container: ModelContainer
    /// Das ausgewählte Board, über seine feste uid.
    var selectedBoard: UUID?

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }

    func boards() -> [Board] {
        (try? context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    func board(_ uid: UUID?) -> Board? {
        guard let uid else { return nil }
        return boards().first { $0.uid == uid }
    }

    /// S-001: legt „Neues Board“ (oder „Neues Board 2“ …) am Ende an und wählt es aus.
    @discardableResult
    func addBoard() -> Board {
        let existing = boards()
        let board = Board(name: BoardName.nextDefault(existing: existing.map(\.name)),
                          sortIndex: (existing.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(board)
        try? context.save()
        selectedBoard = board.uid
        return board
    }

    /// S-003: löscht das Board samt Karten und wählt das Board darüber aus.
    /// (Rückfrage, Bilddateien und Widerrufen kommen mit den jeweiligen Stories.)
    func deleteBoard(_ board: Board) {
        let list = boards()
        let index = list.firstIndex { $0.uid == board.uid } ?? 0
        context.delete(board)
        try? context.save()
        let rest = boards()
        selectedBoard = rest.isEmpty ? nil : rest[max(0, min(index - 1, rest.count - 1))].uid
    }
}
