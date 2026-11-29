import Foundation
import SwiftData
import PinnwerkKit

/// Beispieldaten für Snapshots: APP_SEED=1 mit APP_STORE in /tmp füllt eine leere Datenbank.
/// Nur, was man in der App selbst anlegen kann: Boards mit Namen, Text-, Bild- und
/// Linkkarten, frei platziert und in der Größe verändert (S-001 bis S-018).
@MainActor
enum SeedData {
    static let mainBoardName = "Reiseideen"
    static let emptyBoardName = "Leeres Board"
    static let focusCardPrefix = "Hütte am See"
    static let mainCenter = (x: 330.0, y: 210.0)
    static let mediaBoardName = "Ideen für das Gartenhaus und die Terrasse im nächsten Frühjahr"
    static let mediaCenter = (x: 464.0, y: 300.0)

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
            } else if entry.0 == mediaBoardName {
                board.viewportX = mediaCenter.x
                board.viewportY = mediaCenter.y
                board.zoom = 0.9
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
        if let media = model.boards().first(where: { $0.name == mediaBoardName }) {
            insertMedia(into: media, model: model)
        }
        try? context.save()
        model.selectedBoard = model.boards().first?.uid
    }

    /// Bild- und Linkkarten (S-015 bis S-018): drei Bilder, eine Karte ohne Bilddatei und Links.
    /// Die Bilder werden erzeugt und wie beim Ziehen aus dem Finder in den Bilder-Ordner kopiert.
    private static func insertMedia(into board: Board, model: AppModel) {
        let context = model.container.mainContext
        let tmp = URL(fileURLWithPath: "/tmp/Pinnwerk-seed-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        var z = 10
        func add(_ card: Card) {
            card.zIndex = z
            z += 1
            context.insert(card)
            card.board = board
        }
        let pictures: [(String, Int, Int, Double, Double, Double)] = [
            ("Terrasse Abendlicht.jpg", 1600, 1200, 0.58, 0, 120),
            ("Holzhaus Skizze.jpg", 1200, 1500, 0.08, 344, 0),
            ("Kräuterbeet.jpg", 2000, 1000, 0.30, 0, 444),
        ]
        for (name, w, h, hue, x, y) in pictures {
            let file = tmp.appending(path: name)
            guard TestImages.write(to: file, width: w, height: h, hue: hue),
                  let item = try? model.images.importFile(at: file) else { continue }
            let size = ImageStore.cardSize(pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight)
            let card = Card(kind: .image, x: x, y: y, width: size.width * 0.8, height: size.height * 0.8)
            card.imageFile = item.fileName
            card.text = name
            add(card)
        }
        // S-017: eine Bildkarte, deren Datei fehlt.
        let missing = Card(kind: .image, x: 688, y: 330, width: 200, height: 140)
        missing.imageFile = "\(UUID().uuidString).jpeg"
        missing.text = "Pergola.jpeg"
        add(missing)
        let links: [(String, String, Double, Double)] = [
            ("https://de.wikipedia.org/wiki/Gartenhaus", "Gartenhaus – Wikipedia", 688, 0),
            ("https://www.beispiel-holz.de/terrassendielen/laerche", "", 688, 88),
            ("mailto:schreinerei@example.com", "Schreinerei wegen Angebot fragen", 688, 176),
        ]
        for (url, title, x, y) in links {
            let card = Card(kind: .link, x: x, y: y, width: CardGeometry.linkCardSize.width, height: CardGeometry.linkCardSize.height)
            card.linkURL = url
            card.linkTitle = title
            add(card)
        }
        try? FileManager.default.removeItem(at: tmp)
    }
}
