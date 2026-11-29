import Foundation
import SwiftData
import PinnwerkKit

/// Beispieldaten für Snapshots: APP_SEED=1 mit APP_STORE in /tmp füllt eine leere Datenbank.
/// Nur, was man in der App selbst anlegen kann (Stories S-001 ff.).
@MainActor
enum SeedData {
    static let emptyBoardName = "Leeres Board"

    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignoriert: APP_STORE muss eine Datei in /tmp sein")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Board>())) ?? 0) == 0 else { return }
        let names = ["Reiseideen", "Küche", "Lesestoff",
                     "Ideen für das Gartenhaus und die Terrasse im nächsten Frühjahr", emptyBoardName]
        for (index, name) in names.enumerated() {
            let board = Board(name: name, sortIndex: index)
            context.insert(board)
            guard name != emptyBoardName else { continue }
            let texts = ["Zugverbindung prüfen", "Hütte am See reservieren\nAnzahlung bis Freitag",
                         "Packliste"]
            for (i, text) in texts.enumerated() {
                let card = Card(kind: .text, x: Double(i) * 240, y: Double(i % 2) * 160)
                card.text = text
                card.zIndex = i
                context.insert(card)
                card.board = board
            }
        }
        try? context.save()
        model.selectedBoard = model.boards().first?.uid
    }
}
