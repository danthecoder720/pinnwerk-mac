import Foundation
import SwiftData
import PinnwerkKit

/// Beispieldaten für Snapshots: APP_SEED=1 mit APP_STORE in /tmp füllt eine leere Datenbank.
/// Nur, was man in der App selbst anlegen kann: Boards mit Namen und Textkarten,
/// frei platziert und in der Größe verändert (S-001 bis S-011).
@MainActor
enum SeedData {
    static let mainBoardName = "Reiseideen"
    static let emptyBoardName = "Leeres Board"
    static let focusCardPrefix = "Hütte am See"
    static let mainCenter = (x: 330.0, y: 210.0)

    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignoriert: APP_STORE muss eine Datei in /tmp sein")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Board>())) ?? 0) == 0 else { return }

        let boards: [(String, [(String, Double, Double, Double, Double)])] = [
            (mainBoardName, [
                ("Sommer in Norwegen", 0, 0, 220, 60),
                ("Hütte am See reservieren\nAnzahlung bis Freitag überweisen", 0, 84, 220, 96),
                ("Zugverbindung Oslo – Bergen prüfen, Sitzplatz auf der linken Seite buchen (Aussicht!)", 244, 0, 240, 112),
                ("Packliste", 244, 136, 160, 60),
                ("Wanderschuhe\nRegenjacke\nPowerbank\nKarte offline speichern\nSonnencreme", 428, 136, 200, 150),
                ("Fähre nach Flåm? Fahrplan im Frühjahr nachsehen. Alternativ mit dem Bus über Voss, dann ein Tag Pause in Gudvangen und weiter am nächsten Morgen.", 0, 204, 220, 96),
                ("Budget: 2.400 €", 508, 0, 160, 60),
            ]),
            ("Küche", [("Neue Messer", 0, 0, 200, 60), ("Rezept Linsencurry", 224, 0, 200, 80)]),
            ("Lesestoff", [("Artikel über lokale Software", 0, 0, 240, 80)]),
            ("Ideen für das Gartenhaus und die Terrasse im nächsten Frühjahr", [("Holz ölen", 0, 0, 160, 60)]),
            (emptyBoardName, []),
        ]
        for (index, entry) in boards.enumerated() {
            let board = Board(name: entry.0, sortIndex: index)
            if entry.0 == mainBoardName {
                board.viewportX = mainCenter.x
                board.viewportY = mainCenter.y
            } else {
                board.viewportX = 200
                board.viewportY = 100
            }
            context.insert(board)
            for (i, c) in entry.1.enumerated() {
                let card = Card(kind: .text, x: c.1, y: c.2, width: c.3, height: c.4)
                card.text = c.0
                card.zIndex = i
                context.insert(card)
                card.board = board
            }
        }
        try? context.save()
        model.selectedBoard = model.boards().first?.uid
    }
}
