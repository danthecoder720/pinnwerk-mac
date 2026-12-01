import CoreGraphics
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
        if let main = model.boards().first(where: { $0.name == mainBoardName }) {
            insertOrganize(into: main, model: model)
        }
        insertCreative(model: model, sortIndex: boards.count)
        insertPlanning(model: model, sortIndex: boards.count + 1)
        insertDesign(model: model, sortIndex: boards.count + 2)
        // Ordnen und Denken (S-064 bis S-069): zwei Boards aus den eingebauten Vorlagen.
        _ = BoardTemplate.project.insert(into: context, sortIndex: boards.count + 3)
        _ = BoardTemplate.mindmap.insert(into: context, sortIndex: boards.count + 4)
        _ = BoardTemplate.travel.insert(into: context, sortIndex: boards.count + 5)
        try? context.save()
        insertTrash(model: model)
        try? context.save()
        model.selectedBoard = model.topBoards().first?.uid
    }

    /// Papierkorb (S-054, S-055): ein gelöschtes Board und gelöschte Karten von „Küche“,
    /// vor einer Stunde, vor 3 und vor 26 Tagen gelöscht.
    private static func insertTrash(model: AppModel, now: Date = .now) {
        let context = model.container.mainContext
        let day: TimeInterval = 86_400
        let old = Board(name: "Flohmarkt Frühjahr", sortIndex: 99)
        context.insert(old)
        for (i, text) in ["Stand anmelden", "Preise schreiben", "Kisten vom Dachboden"].enumerated() {
            let card = Card(kind: .text, x: Double(i) * 240, y: 0)
            card.text = text
            context.insert(card)
            card.board = old
        }
        Trash.add(board: old, in: context, now: now - 3 * day)
        context.delete(old)
        guard let kitchen = model.boards().first(where: { $0.name == "Küche" }) else { return }
        for (text, age) in [("Einkaufsliste für Samstag\nTomaten, Basilikum", 3600.0), ("Rezept Pfannkuchen", 26 * day)] {
            let card = Card(kind: .text, x: 0, y: 200)
            card.text = text
            context.insert(card)
            card.board = kitchen
            Trash.add(cards: [card], from: kitchen, in: context, now: now - age)
            context.delete(card)
        }
        model.trashVersion += 1
    }

    static let nestedBoardName = "Norwegen"
    static let deepBoardName = "Bergen"
    static let lockedCardPrefix = "Budget"

    /// Ordnen (S-031 bis S-038): Unterboards zwei Ebenen tief, eine Verknüpfung, eine Spalte,
    /// drei Karten im Fach „Unsortiert“ und eine fixierte Karte. Alles lässt sich in der App so anlegen.
    private static func insertOrganize(into main: Board, model: AppModel) {
        let context = model.container.mainContext
        var z = 100
        func add(_ card: Card, to board: Board) {
            card.zIndex = z
            z += 1
            context.insert(card)
            card.board = board
        }
        func nested(_ name: String, in parent: Board, x: Double, y: Double) -> Board {
            let board = Board(name: name, sortIndex: 0)
            board.isNested = true
            board.viewportX = 260
            board.viewportY = 160
            context.insert(board)
            let card = Card(kind: .board, x: x, y: y, width: CardGeometry.boardCardSize.width, height: CardGeometry.boardCardSize.height)
            card.refBoard = board.uid
            add(card, to: parent)
            return board
        }
        func text(_ t: String, _ x: Double, _ y: Double, _ w: Double = 200, _ h: Double = 60, on board: Board) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = t
            add(card, to: board)
            return card
        }
        let norway = nested(nestedBoardName, in: main, x: 508, y: 84)
        _ = text("Fjordtour mit dem Kajak", 0, 0, 220, 60, on: norway)
        _ = text("Mitternachtssonne ab Mitte Mai", 0, 84, 220, 60, on: norway)
        let bergen = nested(deepBoardName, in: norway, x: 244, y: 0)
        _ = text("Fischmarkt am Hafen", 0, 0, 200, 60, on: bergen)
        _ = text("Fløibanen hoch zum Aussichtspunkt", 224, 0, 220, 60, on: bergen)
        let shortcut = Card(kind: .shortcut, x: 508, y: 224, width: CardGeometry.shortcutCardSize.width,
                            height: CardGeometry.shortcutCardSize.height)
        shortcut.refBoard = bergen.uid
        add(shortcut, to: main)

        // Spalte „Packliste“ mit drei Karten, angeordnet wie in der App.
        let column = Card(kind: .column, x: 244, y: 136, width: 240, height: 100)
        column.text = "Packliste"
        add(column, to: main)
        let items = ["Wanderschuhe", "Regenjacke und Fleece", "Powerbank und Ladekabel"].enumerated().map { i, t in
            let card = text(t, 0, 0, 200, 40, on: main)
            card.columnUID = column.uid
            card.order = i
            return card
        }
        let layout = ColumnLayout.layout(column: CGRect(x: column.x, y: column.y, width: column.width, height: 0),
                                         members: items.map { .init(id: $0.uid, height: 40) })
        for card in items {
            guard let r = layout.rects[card.uid] else { continue }
            (card.x, card.y, card.width, card.height) = (r.minX, r.minY, r.width, r.height)
        }
        column.height = layout.height

        for card in main.cards where card.text.hasPrefix(lockedCardPrefix) { card.locked = true }

        // Fach „Unsortiert“
        let inbox: [(CardKind, String)] = [(.text, "Restaurant-Tipp von Lena"), (.link, "https://www.visitnorway.de"),
                                           (.text, "Mückenschutz kaufen")]
        for (i, (kind, value)) in inbox.enumerated() {
            let card = Card(kind: kind, x: 0, y: 0, width: kind == .link ? CardGeometry.linkCardSize.width : 200,
                            height: kind == .link ? CardGeometry.linkCardSize.height : 60)
            if kind == .link { card.linkURL = value } else { card.text = value }
            card.inInbox = true
            card.order = i
            add(card, to: main)
        }
        model.expandedBoards = [main.uid, norway.uid]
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

    static let creativeBoardName = "Wochenende am See"
    static let creativeCenter = (x: 330.0, y: 200.0)

    /// Kreativ (S-039 bis S-043): Notizzettel in allen Farben, eine farbige Spalte, Pfeile
    /// in mehreren Farben, Boards mit eigener Farbe und eigenem Symbol.
    private static func insertCreative(model: AppModel, sortIndex: Int) {
        let context = model.container.mainContext
        let looks: [String: (CardColor, String)] = [
            mainBoardName: (.sky, "airplane"), "Küche": (.sand, "fork.knife"),
            "Lesestoff": (.lavender, "book"), mediaBoardName: (.sage, "leaf"),
        ]
        for board in model.boards() {
            guard let look = looks[board.name] else { continue }
            board.color = look.0.rawValue
            board.symbol = look.1
        }
        let board = Board(name: creativeBoardName, sortIndex: sortIndex)
        board.viewportX = creativeCenter.x
        board.viewportY = creativeCenter.y
        board.color = CardColor.coral.rawValue
        board.symbol = "heart"
        context.insert(board)
        var z = 0
        func add(_ card: Card) -> Card {
            card.zIndex = z
            z += 1
            context.insert(card)
            card.board = board
            return card
        }
        func note(_ text: String, _ color: CardColor, _ x: Double, _ y: Double, _ w: Double = 180, _ h: Double = 120) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = text
            card.color = color.rawValue
            return add(card)
        }
        let idea = note("Idee\nWochenende am See, Zelt und Kanu mitnehmen", .sand, 0, 0, 180, 150)
        let weather = note("Wetter prüfen: Samstag sonnig, Sonntag Regen", .sky, 290, 30)
        let anna = note("Anna fragen, ob sie mitkommt", .coral, 300, 250, 170, 100)
        let playlist = note("Playlist für die Fahrt", .lavender, 560, 40, 150, 90)
        let food = note("Brot, Käse und Erdbeeren vom Markt", .rose, 560, 230, 160, 110)
        _ = note("Sonnencreme nicht vergessen", .sage, 760, 120, 150, 90)
        let column = add(Card(kind: .column, x: 0, y: 220, width: 220, height: 100))
        column.text = "Packliste"
        column.color = CardColor.sage.rawValue
        let items = ["Schlafsack", "Gaskocher", "Taschenlampe"].enumerated().map { i, t in
            let card = add(Card(kind: .text, x: 0, y: 0, width: 200, height: 40))
            card.text = t
            card.columnUID = column.uid
            card.order = i
            return card
        }
        let layout = ColumnLayout.layout(column: CGRect(x: column.x, y: column.y, width: column.width, height: 0),
                                         members: items.map { .init(id: $0.uid, height: 40) })
        for card in items {
            guard let r = layout.rects[card.uid] else { continue }
            (card.x, card.y, card.width, card.height) = (r.minX, r.minY, r.width, r.height)
        }
        column.height = layout.height
        func arrow(_ a: Card, _ b: Card, _ color: CardColor?) {
            let arrow = add(Card(kind: .arrow, x: 0, y: 0, width: 1, height: 1))
            arrow.fromCard = a.uid
            arrow.toCard = b.uid
            arrow.color = color?.rawValue ?? ""
        }
        arrow(idea, weather, .coral)
        arrow(idea, column, nil)
        arrow(weather, anna, .sky)
        arrow(playlist, food, .lavender)
        // Phase 10b: Striche mit allen drei Stiften (S-044).
        func stroke(_ points: [CGPoint], _ pen: Pen, _ color: CardColor?) {
            if let card = StrokeGeometry.card(points: points, pen: pen, color: color) { _ = add(card) }
        }
        let ellipse = (0...48).map { i -> CGPoint in
            let t = Double(i) / 48 * 2 * .pi + 0.4
            return CGPoint(x: 635 + 92 * cos(t), y: 85 + 62 * sin(t))
        }
        stroke(ellipse, .marker, .coral)
        let sun = (0...32).map { i -> CGPoint in
            let t = Double(i) / 32 * 2 * .pi
            return CGPoint(x: 515 + 14 * cos(t), y: 6 + 14 * sin(t))
        }
        stroke(sun, .fineliner, nil)
        for i in 0..<8 {
            let t = Double(i) / 8 * 2 * .pi
            stroke([CGPoint(x: 515 + 20 * cos(t), y: 6 + 20 * sin(t)), CGPoint(x: 515 + 28 * cos(t), y: 6 + 28 * sin(t))], .fineliner, nil)
        }
        stroke([CGPoint(x: 770, y: 141), CGPoint(x: 830, y: 140), CGPoint(x: 895, y: 142)], .highlighter, .sand)
        let waves = (0...60).map { i -> CGPoint in
            let x = 290 + Double(i) * 7
            return CGPoint(x: x, y: 410 + 7 * sin(Double(i) / 4))
        }
        stroke(waves, .marker, .sky)
        insertListening(add: add, model: model)
    }

    static let designBoardName = "Ideenwand"
    static let designCenter = (x: 360.0, y: 210.0)
    static let readingBoardName = "Lesestoff"

    /// Gestalten (S-058 bis S-061): ein Board mit Karo auf hellblauem Grund, Formen mit Text,
    /// Sticker und Karten in Handschrift, Serif und Mono. „Lesestoff“ bekommt ein Hintergrundbild.
    private static func insertDesign(model: AppModel, sortIndex: Int) {
        let context = model.container.mainContext
        let board = Board(name: designBoardName, sortIndex: sortIndex)
        board.viewportX = designCenter.x
        board.viewportY = designCenter.y
        board.background = BoardPattern.grid.rawValue
        board.backgroundColor = CardColor.sky.rawValue
        board.symbol = "lightbulb"
        board.color = CardColor.sky.rawValue
        context.insert(board)
        var z = 0
        func add(_ card: Card) -> Card {
            card.zIndex = z
            z += 1
            context.insert(card)
            card.board = board
            return card
        }
        func shape(_ kind: ShapeKind, _ text: String, _ color: CardColor?, _ x: Double, _ y: Double, font: CardFont = .system) -> Card {
            let size = kind.defaultSize
            let card = Card(kind: .shape, x: x, y: y, width: size.width, height: size.height)
            card.shape = kind.rawValue
            card.text = text
            card.color = color?.rawValue ?? ""
            card.font = font.rawValue
            return add(card)
        }
        func text(_ t: String, _ font: CardFont, _ x: Double, _ y: Double, _ w: Double, _ h: Double, color: CardColor? = nil) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = t
            card.font = font.rawValue
            card.color = color?.rawValue ?? ""
            return add(card)
        }
        func sticker(_ emoji: String, _ x: Double, _ y: Double) {
            let size = StickerSet.defaultSize
            let card = Card(kind: .sticker, x: x, y: y, width: size.width, height: size.height)
            card.text = emoji
            _ = add(card)
        }
        let cloud = shape(.cloud, "Was machen wir im Sommer?", .sand, 0, 0, font: .hand)
        let bubble = shape(.bubble, "Lass uns zelten!", .coral, 300, 20, font: .hand)
        _ = shape(.circle, "Ziel: Juli", .sage, 560, 0)
        _ = shape(.rectangle, "Budget klären", nil, 300, 220)
        _ = text("Notizen vom Telefonat\nAnna kann ab dem 12., Ben erst später", .hand, 0, 200, 240, 96, color: .lavender)
        _ = text("„Der Weg ist das Ziel.“", .serif, 560, 210, 200, 60)
        _ = text("zelt.pdf  12 MB\nkarte.gpx  1 MB", .mono, 560, 300, 200, 64)
        sticker("☀️", 220, -40)
        sticker("🏕️", 470, 140)
        sticker("⭐️", 130, 310)
        let arrow = add(Card(kind: .arrow, x: 0, y: 0, width: 1, height: 1))
        arrow.fromCard = cloud.uid
        arrow.toCard = bubble.uid

        // Hintergrundbild für „Lesestoff“ (Leer, damit nur das Bild wirkt).
        if let reading = model.boards().first(where: { $0.name == readingBoardName }) {
            let file = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-Seed-Papier-\(UUID().uuidString).jpg")
            if TestImages.write(to: file, width: 1600, height: 1000, hue: 0.12), let item = try? model.images.importFile(at: file) {
                reading.backgroundImage = item.fileName
                reading.background = BoardPattern.plain.rawValue
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    static let previewTitle = "Zeltplatz am Seeufer"
    static let audioTitle = "Lagerfeuer am Abend"
    static let spotifyTitle = "Sommer am See"

    static let planningBoardName = "Hütte streichen"
    static let planningCenter = (x: 400.0, y: 190.0)
    static let swatchName = "Fjordblau"

    /// Planen (S-050 bis S-053): zwei Aufgabenlisten mit erledigten, fälligen, überfälligen
    /// Aufgaben und eine Farbpalette aus Farbkarten in HEX, RGB und HSL.
    private static func insertPlanning(model: AppModel, sortIndex: Int, now: Date = .now) {
        let context = model.container.mainContext
        let board = Board(name: planningBoardName, sortIndex: sortIndex)
        board.viewportX = planningCenter.x
        board.viewportY = planningCenter.y
        board.color = CardColor.sky.rawValue
        board.symbol = "paintbrush"
        context.insert(board)
        var z = 0
        func add(_ card: Card) {
            card.zIndex = z
            z += 1
            context.insert(card)
            card.board = board
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, _ hour: Int) -> Date {
            calendar.date(byAdding: .hour, value: offset * 24 + hour, to: today) ?? now
        }
        func list(_ x: Double, _ y: Double, _ items: [TaskItem], color: CardColor? = nil) {
            let card = Card(kind: .tasks, x: x, y: y, width: 264, height: TaskLayout.height(count: items.count))
            card.items = TaskList.encode(items)
            card.color = color?.rawValue ?? ""
            add(card)
        }
        let title = Card(kind: .text, x: 0, y: 0, width: 264, height: 48)
        title.text = "Vor dem Streichen"
        add(title)
        list(0, 64, [
            TaskItem(text: "Farbmuster bestellen", done: true),
            TaskItem(text: "Fassade abwaschen", due: day(-1, 18)),
            TaskItem(text: "Pinsel und Rollen kaufen", due: day(0, 17)),
            TaskItem(text: "Gerüst beim Nachbarn leihen", due: day(1, 9)),
            TaskItem(text: "Wetterbericht prüfen", due: day(4, 8), remind: false),
            TaskItem(text: "Abdeckfolie"),
        ])
        list(288, 64, [
            TaskItem(text: "Grundierung auftragen", due: day(6, 10)),
            TaskItem(text: "Erster Anstrich"),
            TaskItem(text: "Fensterrahmen weiß", done: true),
        ], color: .sage)
        let palette = Card(kind: .text, x: 592, y: 0, width: 196 * 2 - 16, height: 48)
        palette.text = "Farben für die Hütte"
        add(palette)
        let swatches: [(String, String, SwatchFormat)] = [
            (swatchName, "#2F6690", .hex), ("Schwedenrot", "#8E2C22", .rgb),
            ("Moosgrün", "#6B7F4A", .hsl), ("Sand", "#E8D9B5", .hex),
        ]
        for (i, s) in swatches.enumerated() {
            let card = Card(kind: .swatch, x: 592 + Double(i % 2) * 196, y: 64 + Double(i / 2) * 196,
                            width: SwatchLayout.size.width, height: SwatchLayout.size.height)
            card.text = s.0
            card.swatch = s.1
            card.swatchFormat = s.2.rawValue
            add(card)
        }
    }

    /// Phase 10c (S-047 bis S-049): Linkkarte mit Vorschaubild, Audiokarte mit Cover und eine
    /// Spotify-Karte. Bilder und Ton werden erzeugt, nichts kommt aus dem Netz.
    private static func insertListening(add: (Card) -> Card, model: AppModel) {
        let tmp = URL(fileURLWithPath: "/tmp/Pinnwerk-seed-audio-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let preview = Card(kind: .link, x: 0, y: 470, width: CardGeometry.linkPreviewSize.width, height: CardGeometry.linkPreviewSize.height)
        preview.linkURL = "https://www.beispiel-see.de/zeltplatz"
        preview.linkTitle = previewTitle
        if let data = TestImages.pngData(width: 520, height: 284, hue: 0.55) { preview.imageFile = (try? model.images.importData(data))?.fileName ?? "" }
        _ = add(preview)
        let wav = tmp.appending(path: "Lagerfeuer.wav")
        let audio = Card(kind: .audio, x: 300, y: 480, width: MediaCardLayout.size.width, height: MediaCardLayout.size.height)
        if TestAudio.write(to: wav, seconds: 4), let file = try? model.audio.importFile(at: wav) { audio.mediaFile = file }
        audio.text = audioTitle
        audio.artist = "Die Wanderer"
        audio.duration = 187
        if let data = TestImages.pngData(width: 200, height: 200, hue: 0.08) { audio.imageFile = (try? model.images.importData(data))?.fileName ?? "" }
        _ = add(audio)
        let spotify = Card(kind: .link, x: 300, y: 590, width: MediaCardLayout.size.width, height: MediaCardLayout.size.height)
        spotify.linkURL = "https://open.spotify.com/track/0Pinnwerk0Beispiel0Lied0"
        spotify.linkTitle = spotifyTitle
        spotify.artist = "Seebrise"
        spotify.color = CardColor.sage.rawValue
        if let data = TestImages.pngData(width: 200, height: 200, hue: 0.38) { spotify.imageFile = (try? model.images.importData(data))?.fileName ?? "" }
        _ = add(spotify)
    }
}
