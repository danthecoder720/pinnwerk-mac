import AppIntents
import Foundation
import SwiftData
import PinnwerkKit

// Kurzbefehle und Siri (S-073): „Notiz anlegen“ und „Board öffnen“.
// Die Aktionen laufen in der App; AppModel.current ist das Modell des Fensters.

struct BoardEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Board"
    static let defaultQuery = BoardQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BoardQuery: EntityStringQuery {
    @MainActor
    private func all() -> [BoardEntity] {
        guard let model = AppModel.current else { return [] }
        return model.topBoards().map { BoardEntity(id: $0.uid, name: $0.name) }
    }

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [BoardEntity] {
        let wanted = Set(identifiers)
        guard let model = AppModel.current else { return [] }
        let context = model.container.mainContext
        let boards = (try? context.fetch(FetchDescriptor<Board>())) ?? []
        return boards.filter { wanted.contains($0.uid) && !$0.isDeleted }.map { BoardEntity(id: $0.uid, name: $0.name) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [BoardEntity] {
        all().filter { $0.name.localizedStandardContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [BoardEntity] { all() }
}

enum PinnwerkIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case emptyNote
    case boardMissing

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "Pinnwerk ist noch nicht bereit. Versuche es gleich noch einmal."
        case .emptyNote: "Die Notiz ist leer."
        case .boardMissing: "Dieses Board gibt es nicht mehr."
        }
    }
}

struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Notiz anlegen"
    static let description = IntentDescription("Legt eine Notiz in „Unsortiert“ eines Boards. Eine Web-Adresse wird eine Linkkarte.")
    static let openAppWhenRun = false

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    @Parameter(title: "Board", description: "Ohne Angabe: das zuletzt gezeigte Board")
    var board: BoardEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Notiz \(\.$text) in \(\.$board) anlegen")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = AppModel.current else { throw PinnwerkIntentError.notReady }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PinnwerkIntentError.emptyNote }
        var target: Board?
        if let board {
            guard let found = model.board(board.id) else { throw PinnwerkIntentError.boardMissing }
            target = found
        }
        guard let card = model.addToInbox(text: text, board: target) else { throw PinnwerkIntentError.emptyNote }
        return .result(dialog: "In „Unsortiert“ von „\(card.board?.name ?? "Pinnwerk")“ gelegt.")
    }
}

struct OpenBoardIntent: AppIntent {
    static let title: LocalizedStringResource = "Board öffnen"
    static let description = IntentDescription("Öffnet ein Board in Pinnwerk.")
    static let openAppWhenRun = true

    @Parameter(title: "Board")
    var board: BoardEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$board) öffnen")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let model = AppModel.current else { throw PinnwerkIntentError.notReady }
        guard model.board(board.id) != nil else { throw PinnwerkIntentError.boardMissing }
        model.selectedBoard = board.id
        return .result()
    }
}

struct PinnwerkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(),
                    phrases: ["Notiz in \(.applicationName) anlegen", "Neue \(.applicationName)-Notiz"],
                    shortTitle: "Notiz anlegen", systemImageName: "square.and.pencil")
        AppShortcut(intent: OpenBoardIntent(),
                    phrases: ["\(\.$board) in \(.applicationName) öffnen", "Board in \(.applicationName) öffnen"],
                    shortTitle: "Board öffnen", systemImageName: "rectangle.on.rectangle")
    }
}
