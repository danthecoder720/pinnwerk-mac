import AppKit
import Combine
import Foundation
import SwiftData
import PinnwerkKit

/// Zustand, den Menüs, Symbolleiste und Ansichten teilen.
@Observable
final class AppModel {
    let container: ModelContainer
    /// Das ausgewählte Board, über seine feste uid.
    var selectedBoard: UUID? { didSet { MenuState.shared.update(hasBoard: selectedBoard != nil) } }
    /// Board, dessen Name gerade in der Seitenleiste bearbeitet wird (S-001, S-002).
    var renamingBoard: UUID?
    /// Board, für das die Rückfrage „löschen?“ offen ist (S-003).
    var boardToDelete: UUID?
    /// Zoomstufe der Fläche in Prozent, für die Symbolleiste.
    var zoomPercent = 100

    @ObservationIgnored weak var canvas: BoardCanvasView?
    @ObservationIgnored private lazy var saver = Debouncer(delay: .milliseconds(500)) { [weak self] in self?.saveNow() }
    @ObservationIgnored private(set) var lastSaveError: String?

    /// Für AppDelegate (Speichern beim Beenden).
    static weak var current: AppModel?

    init(container: ModelContainer) {
        self.container = container
        Self.current = self
        NotificationCenter.default.addObserver(forName: NSApplication.willResignActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushSave() }
        }
    }

    private var context: ModelContext { container.mainContext }

    // MARK: Speichern (S-013)

    /// Nach jeder Änderung: speichert 0,5 s nach der letzten Änderung.
    func scheduleSave() { saver.schedule() }

    /// Sofort speichern, beim Beenden und beim Wechsel in eine andere App.
    func flushSave() {
        canvas?.endEditingForSave()
        saver.flush()
        if context.hasChanges { saveNow() }
    }

    func saveNow() {
        do {
            try context.save()
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
            print("Speichern fehlgeschlagen: \(error)")
            saver.schedule()  // erneut versuchen
        }
    }

    // MARK: Boards

    func boards() -> [Board] {
        (try? context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    func board(_ uid: UUID?) -> Board? {
        guard let uid else { return nil }
        return boards().first { $0.uid == uid }
    }

    /// S-001: legt „Neues Board“ (oder „Neues Board 2“ …) am Ende an, wählt es aus
    /// und markiert den Namen zum Umbenennen.
    @discardableResult
    func addBoard(rename: Bool = true) -> Board {
        let existing = boards()
        let board = Board(name: BoardName.nextDefault(existing: existing.map(\.name)),
                          sortIndex: (existing.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(board)
        saveNow()
        selectedBoard = board.uid
        if rename { renamingBoard = board.uid }
        return board
    }

    /// S-002: Ein leerer Name wird abgelehnt, das Board behält den alten Namen.
    @discardableResult
    func rename(_ uid: UUID, to text: String) -> Bool {
        defer { renamingBoard = nil }
        guard let board = board(uid), let name = BoardName.clean(text) else { return false }
        if board.name != name {
            board.name = name
            scheduleSave()
        }
        return true
    }

    /// S-003: Rückfrage anzeigen.
    func askToDelete(_ uid: UUID?) {
        guard let uid, board(uid) != nil else { return }
        boardToDelete = uid
    }

    /// S-003: löscht das Board samt Karten und wählt das Board darüber aus.
    func deleteBoard(_ board: Board) {
        let list = boards()
        let index = list.firstIndex { $0.uid == board.uid } ?? 0
        context.delete(board)
        saveNow()
        let rest = boards()
        selectedBoard = rest.isEmpty ? nil : rest[max(0, min(index - 1, rest.count - 1))].uid
    }

    /// S-004: neue Reihenfolge aus der Seitenleiste übernehmen.
    func moveBoards(from source: IndexSet, to destination: Int) {
        for (index, board) in BoardOrder.moved(boards(), from: source, to: destination).enumerated()
        where board.sortIndex != index {
            board.sortIndex = index
        }
        scheduleSave()
    }
}

/// Spiegel für die Menüleiste: SwiftUI-Menüs beobachten @Observable nicht zuverlässig
/// (siehe bama:swift-swiftui, „Menu commands“).
final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published private(set) var hasBoard = false
    func update(hasBoard: Bool) { if self.hasBoard != hasBoard { self.hasBoard = hasBoard } }
}

extension BoardCanvasView {
    /// Beim Speichern vor dem Beenden: offene Bearbeitung übernehmen, Ausschnitt merken.
    func endEditingForSave() {
        endEditing()
    }
}
