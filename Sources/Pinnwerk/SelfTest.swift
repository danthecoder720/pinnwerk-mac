import AppKit
import SwiftData
import PinnwerkKit

/// Selbsttest: ruft die echten Funktionen der App auf einer Testdatenbank auf,
/// schreibt PASS oder FAIL je Prüfung und beendet sich mit 0 oder 1.
///   APP_STORE=/tmp/Pinnwerk-self.store Pinnwerk --selftest
///   … --selftest-persist-write   Text tippen und sofort beenden (S-013)
///   … --selftest-persist-read    nach dem Neustart prüfen, dass der Text da ist
/// (tools/selftest.sh macht alle drei.) Für jede Story mit Logik kommt eine Prüfung dazu.
@MainActor
enum SelfTest {
    static var requested: Bool { mode != nil }
    static var mode: String? {
        CommandLine.arguments.first { $0.hasPrefix("--selftest") }
    }
    /// Gelesen von AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0
    static let persistText = "Neustart-Test\nZeile 2 🙂 äöü"
    /// Ganze Sekunden: So übersteht das Datum das Speichern ohne Rundung.
    static let persistDue = Date(timeIntervalSince1970: 2_100_000_000)

    static func runIfRequested(model: AppModel) {
        guard let mode else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST abgelehnt: APP_STORE auf eine Datei in /tmp setzen")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            switch mode {
            case "--selftest-persist-write": await persistWrite(model)
            case "--selftest-persist-read": persistRead(model)
            default: await main(model)
            }
            print(failures == 0 ? "SELFTEST PASS \(count) Prüfungen" : "SELFTEST FAIL \(failures) von \(count) Prüfungen")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    // MARK: Hauptlauf

    private static func main(_ model: AppModel) async {
        let context = model.container.mainContext
        func cardCount() -> Int { (try? context.fetchCount(FetchDescriptor<Card>())) ?? -1 }

        // Boards
        let before = model.boards().count
        let first = model.addBoard()
        check("S-001 Neues Board legt ein Board an", model.boards().count == before + 1)
        check("S-001 das neue Board ist ausgewählt und zum Umbenennen markiert",
              model.selectedBoard == first.uid && model.renamingBoard == first.uid)
        model.renamingBoard = nil
        let second = model.addBoard(rename: false)
        check("S-001 zweites Board heißt „Neues Board 2“", second.name == "Neues Board 2", "heißt „\(second.name)“")
        check("S-002 leerer Name wird abgelehnt", !model.rename(first.uid, to: "   ") && first.name == "Neues Board")
        model.rename(first.uid, to: "  Reise   ideen ")
        check("S-002 Umbenennen übernimmt den bereinigten Namen", first.name == "Reise ideen", first.name)
        let third = model.addBoard(rename: false)
        model.moveBoards(from: [2], to: 0)
        check("S-004 Reihenfolge ändern", model.boards().map(\.uid) == [third.uid, first.uid, second.uid])

        // Fläche
        model.selectedBoard = first.uid
        guard await waitFor({ model.canvas?.board?.uid == first.uid }), let canvas = model.canvas else {
            check("Fläche zeigt das Board", false)
            return
        }
        canvas.setViewport(Viewport(centerX: 0, centerY: 0, zoom: 1))
        canvas.snapping = false

        // S-014 Eine Fläche, die ein Board vor ihrer ersten Größe bekommt (Fensterstart),
        // zeichnet danach trotzdem den Text aller sichtbaren Karten.
        let probeBoard = model.addBoard(rename: false)
        for i in 0..<6 {
            let c = Card(kind: .text, x: Double(i) * 60, y: 0)
            c.text = "Probe \(i)"
            context.insert(c)
            c.board = probeBoard
        }
        let fresh = BoardCanvasView(frame: .zero)
        fresh.show(probeBoard)
        fresh.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        fresh.layoutSubtreeIfNeeded()
        fresh.layout()
        check("S-014 beim Fensterstart zeichnen alle sichtbaren Karten ihren Text",
              fresh.cardCount == 6 && fresh.visibleCardsWithoutText == 0, "\(fresh.visibleCardsWithoutText) ohne Text")
        fresh.show(nil)
        model.deleteBoard(probeBoard)
        model.selectedBoard = first.uid
        // Nach dem Board-Wechsel hängt SwiftUI die Fläche kurz um; warten, bis sie wieder im Fenster ist.
        _ = await waitFor { model.canvas?.board?.uid == first.uid && model.canvas?.window != nil }
        check("S-014 die Fläche im Fenster zeigt alle sichtbaren Texte", canvas.visibleCardsWithoutText == 0)

        // S-008 Doppelklick auf freie Fläche
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 100, y: 100)), clicks: 2)
        let card = first.cards.first
        check("S-008 Doppelklick legt eine Textkarte an", first.cards.count == 1)
        check("S-008 die Karte liegt an der Klickstelle",
              card.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) } == CardGeometry.newTextCardRect(at: CGPoint(x: 100, y: 100)))
        check("S-008 man kann sofort tippen", canvas.editingID == card?.uid && canvas.window?.firstResponder is NSTextView,
              "Fenster \(canvas.window == nil ? "fehlt" : "da"), dieselbe Fläche \(canvas === model.canvas), key \(canvas.window?.isKeyWindow == true), Responder \(String(describing: canvas.window?.firstResponder.map { type(of: $0) }))")

        // S-009 Text tippen
        let typed = "Zeile 1\nZeile 2 🙂"
        (canvas.window?.firstResponder as? NSTextView)?.insertText(typed, replacementRange: NSRange(location: 0, length: 0))
        canvas.endEditing()
        check("S-009 mehrzeiliger Text und Emojis bleiben unverändert", card?.text == typed, card?.text ?? "nil")
        check("S-009 Esc/Klick daneben beendet die Bearbeitung", canvas.editingID == nil)

        // S-008 leere Karte verschwindet
        canvas.createTextCard(at: CGPoint(x: 600, y: 600))
        let withEmpty = cardCount()
        canvas.endEditing()
        check("S-008 leere Karte verschwindet beim Verlassen",
              withEmpty == 2 && cardCount() == 1 && canvas.cardCount == 1, "\(withEmpty) → \(cardCount())")

        // S-008 neue Karte liegt oben
        if let card {
            card.zIndex = 7
            let newer = canvas.createTextCard(at: CGPoint(x: 400, y: 400))
            (canvas.window?.firstResponder as? NSTextView)?.insertText("oben", replacementRange: NSRange(location: 0, length: 0))
            canvas.endEditing()
            check("S-008 neue Karte liegt über allen anderen", (newer?.zIndex ?? 0) > card.zIndex)
            if let newer { canvas.select([newer.uid]); canvas.deleteSelection() }
        }

        // S-010 Ziehen bei 50 %
        canvas.setViewport(Viewport(centerX: 0, centerY: 0, zoom: 0.5))
        if let card {
            let startX = card.x, startY = card.y
            let center = canvas.viewPoint(ofCanvas: CGPoint(x: card.x + 30, y: card.y + 30))
            drag(canvas, from: center, by: CGSize(width: 48, height: 32))
            check("S-010 Ziehen bewegt die Karte in Flächenkoordinaten (50 % → doppelter Weg)",
                  abs(card.x - (startX + 96)) < 0.01 && abs(card.y - (startY + 64)) < 0.01,
                  "x \(card.x - startX), y \(card.y - startY)")
            check("S-010 gezogene Karte kommt nach vorne", card.zIndex >= (first.cards.map(\.zIndex).max() ?? 0))

            canvas.select([card.uid])
            let x = card.x
            key(canvas, code: 124)  // Pfeil rechts
            key(canvas, code: 124, flags: .shift)
            check("S-010 Pfeiltasten bewegen um 1 und mit ⇧ um 10 Punkte", abs(card.x - (x + 11)) < 0.01)

            // S-011 Mindestgröße
            canvas.resizeSelection(dw: -5000, dh: -5000)
            check("S-011 Mindestgröße 80 × 40", card.width == 80 && card.height == 40, "\(card.width) × \(card.height)")
            canvas.setRect(of: card, to: CGRect(x: card.x, y: card.y, width: 220, height: 96))
        }

        // S-006 Zoomgrenzen
        canvas.zoom(by: 1000, around: CGPoint(x: 10, y: 10))
        let maxZoom = canvas.viewport.zoom
        canvas.zoom(by: 0.00001, around: CGPoint(x: 10, y: 10))
        check("S-006 Zoom bleibt zwischen 10 % und 400 %", maxZoom == 4 && canvas.viewport.zoom == 0.1)

        // S-007 Ausschnitt je Board
        let wanted = Viewport(centerX: 333, centerY: -444, zoom: 0.5)
        canvas.setViewport(wanted)
        model.selectedBoard = second.uid
        _ = await waitFor { canvas.board?.uid == second.uid }
        model.selectedBoard = first.uid
        _ = await waitFor { canvas.board?.uid == first.uid }
        check("S-007 Ausschnitt bleibt beim Boardwechsel erhalten", canvas.viewport == wanted, "\(canvas.viewport)")

        // S-012 Löschen
        if let card {
            let id = card.uid
            canvas.select([id])
            key(canvas, code: 51)  // Löschtaste
            let gone = ((try? context.fetch(FetchDescriptor<Card>()))?.contains { $0.uid == id }) == false
            check("S-012 ⌫ löscht die ausgewählte Karte aus der Datenbank", gone && canvas.cardCount == 0)
        }

        // S-013 automatisch speichern
        canvas.createTextCard(at: CGPoint(x: 0, y: 0))
        (canvas.window?.firstResponder as? NSTextView)?.insertText("gespeichert?", replacementRange: NSRange(location: 0, length: 0))
        try? await Task.sleep(for: .seconds(1))
        check("S-013 spätestens 1 Sekunde nach der Eingabe gespeichert", !context.hasChanges)
        canvas.endEditing()

        await media(model, canvas)
        await editing(model, canvas)
        await backup(model, canvas)
        await organize(model, canvas)
        await creative(model, canvas)
        await drawing(model, canvas)
        await listening(model, canvas)
        await planning(model, canvas)
        await safety(model, canvas)
        await design(model, canvas)
        await structure(model, canvas)
        await capture(model, canvas)
        menus()
        symbols()

        // S-003 Board löschen
        let doomed = model.addBoard(rename: false)
        let doomedCard = Card(kind: .text, x: 0, y: 0)
        context.insert(doomedCard)
        doomedCard.board = doomed
        model.saveNow()
        let cardsBefore = cardCount()
        let doomedID = doomed.uid
        let above = model.boards().dropLast().last?.uid
        model.askToDelete(doomedID)
        check("S-003 Rückfrage wird angezeigt", model.boardToDelete == doomedID)
        model.boardToDelete = nil
        model.deleteBoard(doomed)
        check("S-003 Löschen entfernt das Board und seine Karten",
              model.board(doomedID) == nil && cardCount() == cardsBefore - 1)
        check("S-003 danach ist das Board darüber ausgewählt", model.selectedBoard == above)
    }

    // MARK: Bilder und Links (S-015 bis S-020)

    private static func media(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let tmp = URL(fileURLWithPath: "/tmp/Pinnwerk-selftest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        canvas.setViewport(Viewport(centerX: 0, centerY: 0, zoom: 1))
        canvas.snapping = false
        canvas.select([])

        // S-015 Bild und Nicht-Bild auf einmal ablegen
        let photo = tmp.appending(path: "Foto.jpg")
        let note = tmp.appending(path: "Notiz.txt")
        TestImages.write(to: photo, width: 1600, height: 1200, hue: 0.6)
        try? "Kein Bild".write(to: note, atomically: true, encoding: .utf8)
        let before = canvas.cardCount
        let drop = CGPoint(x: 300, y: 200)
        let cards = await canvas.importImages([photo, note], at: drop)
        check("S-015 ein Bild ergibt eine Karte, die Textdatei keine", cards.count == 1 && canvas.cardCount == before + 1)
        check("S-015 Hinweis bei einer Datei, die kein Bild ist", model.notice == "Diese Datei ist kein unterstütztes Bild.",
              model.notice ?? "kein Hinweis")
        if let c = cards.first {
            check("S-015 Seitenverhältnis des Bildes, höchstens 400 Punkte breit", c.width == 400 && c.height == 300,
                  "\(c.width) × \(c.height)")
            check("S-015 die Karte liegt an der Ablagestelle", abs(c.x + 200 - drop.x) < 0.5 && abs(c.y + 150 - drop.y) < 0.5)
            check("S-015 Kopie im Bilder-Ordner der Testdatenbank",
                  model.images.exists(c.imageFile) && model.images.fileURL(c.imageFile).path.hasPrefix("/tmp/"))
            try? FileManager.default.removeItem(at: photo)
            _ = await waitFor { canvas.loadedImageStep(c.uid) > 0 }
            check("S-017 das Bild erscheint verkleinert, auch nachdem das Original gelöscht ist",
                  (1...1024).contains(canvas.loadedImageStep(c.uid)), "Stufe \(canvas.loadedImageStep(c.uid))")
            canvas.select([c.uid])
            let handle = canvas.viewPoint(ofCanvas: CGPoint(x: c.x + c.width - 3, y: c.y + c.height - 3))
            drag(canvas, from: handle, by: CGSize(width: -200, height: 12))
            check("Bildkarten behalten beim Ziehen am Griff ihr Seitenverhältnis",
                  c.width < 400 && abs(c.height / c.width - 0.75) < 0.01, "\(c.width) × \(c.height)")
        }

        // S-015 mehrere Bilder: eigene Karten, leicht versetzt
        var many: [URL] = []
        for i in 0..<3 {
            let url = tmp.appending(path: "Bild \(i).png")
            TestImages.write(to: url, width: 300, height: 200, hue: Double(i) / 3, type: .png)
            many.append(url)
        }
        let three = await canvas.importImages(many, at: CGPoint(x: 900, y: 0))
        check("S-015 drei Bilder ergeben drei Karten, je 24 Punkte versetzt", three.count == 3
              && abs(three[2].x - three[0].x - 48) < 0.01 && abs(three[2].y - three[0].y - 48) < 0.01)

        // S-016 Einsetzen aus einer eigenen Zwischenablage (die echte bleibt unberührt)
        let pb = NSPasteboard(name: NSPasteboard.Name("Pinnwerk-Selbsttest-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setData(TestImages.pngData(width: 200, height: 100, hue: 0.1), forType: .png)
        let center = canvas.visibleCenter
        let pasted = await canvas.insertContents(of: pb, at: center)
        let pastedCard = canvas.selection.first.flatMap(canvas.card)
        check("S-016 eingesetztes Bild liegt in der Mitte des sichtbaren Bereichs", pasted && pastedCard?.kind == .image
              && abs((pastedCard?.x ?? 0) + (pastedCard?.width ?? 0) / 2 - center.x) < 0.5)
        check("S-016 als Kopie im Bilder-Ordner", model.images.exists(pastedCard?.imageFile ?? ""))

        // S-017 fehlende Bilddatei
        if let board = canvas.board, let context = board.modelContext {
            let lost = Card(kind: .image, x: 0, y: 400, width: 200, height: 140)
            lost.imageFile = "\(UUID().uuidString).jpeg"
            lost.text = "Verschwunden.jpeg"
            context.insert(lost)
            lost.board = board
            canvas.reloadCards()
            let found = await waitFor { canvas.isImageMissing(lost.uid) }
            check("S-017 fehlt die Bilddatei, zeigt die Karte „Bild fehlt“", found)
            let labels = (canvas.accessibilityChildren() as? [NSAccessibilityElement])?.compactMap { $0.accessibilityLabel() } ?? []
            check("S-017 VoiceOver sagt „Bildkarte, Bild fehlt“", labels.contains("Bildkarte, Bild fehlt"))
        }

        // S-018 Links: Adresse einsetzen, Text einsetzen, Link mit Titel ziehen
        pb.clearContents()
        pb.setString("https://www.vy.no/de/reise", forType: .string)
        await canvas.insertContents(of: pb, at: center)
        let link = canvas.selection.first.flatMap(canvas.card)
        check("S-018 eingesetzte Adresse wird eine Linkkarte ohne eigenen Titel",
              link?.kind == .link && link?.linkURL == "https://www.vy.no/de/reise" && link?.linkTitle == "")
        pb.clearContents()
        pb.setString("z.B. morgen anrufen", forType: .string)
        await canvas.insertContents(of: pb, at: center)
        check("S-018 normaler Text wird keine Linkkarte, sondern eine Textkarte",
              canvas.selection.first.flatMap(canvas.card)?.kind == .text)
        pb.clearContents()
        pb.writeObjects([URL(string: "https://de.wikipedia.org/wiki/Fjord")! as NSURL])
        pb.setString("Fjord – Wikipedia", forType: BoardCanvasView.urlNameType)
        await canvas.insertContents(of: pb, at: center)
        check("S-018 ein gezogener Link übernimmt den Titel, den der Browser mitgibt",
              canvas.selection.first.flatMap(canvas.card)?.linkTitle == "Fjord – Wikipedia")
        pb.clearContents()
        pb.setString("ftp://alt.example.org", forType: .string)
        await canvas.insertContents(of: pb, at: center)
        check("S-018 ftp-Adressen werden keine Linkkarte", canvas.selection.first.flatMap(canvas.card)?.kind != .link)

        // S-018 Sheet „Neuer Link“
        model.askForNewLink()
        check("S-018 ⇧⌘L öffnet das Sheet „Neuer Link“", model.linkSheet != nil && model.linkSheet?.editing == nil)
        if let request = model.linkSheet, let url = LinkAddress.parse("www.beispiel.de") {
            model.finishLinkSheet(request, url: url, title: "")
        }
        let sheetLink = canvas.selection.first.flatMap(canvas.card)
        check("S-018 „Hinzufügen“ legt die Linkkarte an, ohne Schema mit https://",
              model.linkSheet == nil && sheetLink?.linkURL == "https://www.beispiel.de")

        // S-019 Titel direkt bearbeiten, Adresse über das Sheet
        if let link {
            canvas.beginEditing(link.uid)
            let field = canvas.window?.firstResponder as? NSTextView
            field?.selectAll(nil)
            field?.insertText("Zugtickets", replacementRange: NSRange(location: NSNotFound, length: 0))
            canvas.endEditing()
            check("S-019 Doppelklick/↩ bearbeitet den Titel, die Adresse bleibt",
                  link.linkTitle == "Zugtickets" && link.linkURL == "https://www.vy.no/de/reise")
            canvas.updateLink(link.uid, url: URL(string: "https://www.sj.se")!, title: link.linkTitle)
            check("S-019 „Adresse bearbeiten …“ ändert die Adresse, der Titel bleibt",
                  link.linkURL == "https://www.sj.se" && link.linkTitle == "Zugtickets")
            let labels = (canvas.accessibilityChildren() as? [NSAccessibilityElement])?.compactMap { $0.accessibilityLabel() } ?? []
            check("S-019 VoiceOver sagt „Link: Titel, Domain“", labels.contains("Link: Zugtickets, sj.se"))

            // S-020 Öffnen: einfacher Klick wählt nur aus, ⌘-Klick öffnet
            var opened: [URL] = []
            canvas.openURL = { opened.append($0) }
            canvas.select([])
            // Freie Stelle, damit keine später eingesetzte Karte darüberliegt.
            canvas.setRect(of: link, to: CGRect(x: -420, y: -320, width: link.width, height: link.height))
            let p = canvas.viewPoint(ofCanvas: CGPoint(x: link.x + 20, y: link.y + 20))
            click(canvas, at: p)
            check("S-020 ein einfacher Klick wählt nur aus", opened.isEmpty && canvas.selection == [link.uid])
            check("S-020 „Im Browser öffnen“ (⌘O) ist dann im Menü aktiv", MenuState.shared.selectedLink)
            click(canvas, at: p, flags: .command)
            check("S-020 ⌘-Klick öffnet den Link im Standardbrowser", opened == [URL(string: "https://www.sj.se")!])
            canvas.openURL = { NSWorkspace.shared.open($0) }
        }
        model.notice = nil
        model.saveNow()
    }

    // MARK: Menüleiste (S-025)

    private static func menuItems(_ menu: NSMenu?) -> [NSMenuItem] {
        (menu?.items ?? []).flatMap { item in [item] + (item.submenu.map { menuItems($0) } ?? []) }
    }

    private static func menus() {
        guard let main = NSApp.mainMenu else { return check("S-025 Menüleiste vorhanden", false) }
        if ProcessInfo.processInfo.environment["APP_MENU_DUMP"] == "1" {
            for top in main.items {
                print("MENU \(top.title)")
                for item in top.submenu?.items ?? [] where !item.isSeparatorItem {
                    let mods = item.keyEquivalentModifierMask
                    let key = item.keyEquivalent.isEmpty ? "" : " [\(mods.contains(.control) ? "⌃" : "")\(mods.contains(.option) ? "⌥" : "")\(mods.contains(.shift) ? "⇧" : "")\(mods.contains(.command) ? "⌘" : "")\(item.keyEquivalent.uppercased())]"
                    print("MENU   \(item.title)\(key)\(item.isHidden ? " (versteckt)" : "")\(item.isAlternate ? " (Alternative)" : "")")
                }
            }
        }
        func find(_ top: String, _ title: String) -> NSMenuItem? {
            main.items.first { $0.title == top }?.submenu?.items.first { $0.title.hasPrefix(title) }
        }
        let expected: [(String, String, String, NSEvent.ModifierFlags)] = [
            ("Ablage", "Neues Board", "n", [.command]),
            ("Ablage", "Board umbenennen", "", []),
            ("Ablage", "Board löschen …", "", []),
            ("Ablage", "Sicherung exportieren …", "e", [.command, .shift]),
            ("Ablage", "Sicherung importieren …", "i", [.command, .shift]),
            ("Ablage", "Neues Board aus Vorlage …", "n", [.command, .option, .shift]),
            ("Ablage", "Board als Vorlage sichern …", "", []),
            ("Ablage", "Schnell-Notiz", "n", [.control, .option]),
            ("Bearbeiten", "Als Text einsetzen", "v", [.command, .option, .shift]),
            ("Karte", "Neuer Rahmen", "g", [.command, .option]),
            ("Karte", "Neue Tabelle", "", []),
            ("Karte", "Neuer Zeitstrahl", "", []),
            ("Karte", "Neues Kanban", "", []),
            ("Karte", "Neue Mindmap", "", []),
            ("Karte", "Mindmap-Modus", "m", [.command, .option]),
            ("Karte", "Ausrichten", "", []),
            ("Bearbeiten", "Widerrufen", "z", [.command]),
            ("Bearbeiten", "Wiederholen", "z", [.command, .shift]),
            ("Bearbeiten", "Ausschneiden", "x", [.command]),
            ("Bearbeiten", "Kopieren", "c", [.command]),
            ("Bearbeiten", "Einsetzen", "v", [.command]),
            ("Bearbeiten", "Duplizieren", "d", [.command]),
            ("Bearbeiten", "Löschen", "", []),
            ("Bearbeiten", "Alles auswählen", "a", [.command]),
            ("Karte", "Neue Textkarte", "n", [.command, .shift]),
            ("Karte", "Neuer Notizzettel", "m", [.command, .shift]),
            ("Karte", "Pfeile ziehen", "a", [.command, .shift]),
            ("Karte", "Mit Pfeil verbinden", "j", [.command, .shift]),
            ("Karte", "Zeichnen", "d", [.command, .shift]),
            ("Karte", "Stift", "", []),
            ("Karte", "Farbe", "", []),
            ("Karte", "Neues Unterboard", "n", [.command, .option]),
            ("Karte", "Neue Spalte", "k", [.command, .shift]),
            ("Karte", "Neuer Link …", "l", [.command, .shift]),
            ("Karte", "Neue Aufgabenliste", "c", [.command, .shift]),
            ("Karte", "Neue Farbkarte", "r", [.command, .shift]),
            ("Karte", "Bild hinzufügen …", "b", [.command, .shift]),
            ("Karte", "Audio hinzufügen …", "t", [.command, .shift]),
            ("Karte", "Abspielen oder anhalten", "p", [.command, .shift]),
            ("Karte", "Bearbeiten", "", []),
            ("Karte", "Im Browser öffnen", "o", [.command]),
            ("Karte", "Anordnen", "", []),
            ("Karte", "Position fixieren", "", []),
            ("Karte", "In „Unsortiert“ legen", "", []),
            ("Darstellung", "Übergeordnetes Board", "", []),
            ("Darstellung", "Fach „Unsortiert“", "u", [.command, .shift]),
            ("Darstellung", "Informationen", "i", [.command, .option]),
            ("Darstellung", "Vergrößern", "+", [.command]),
            ("Darstellung", "Verkleinern", "-", [.command]),
            ("Darstellung", "Originalgröße", "0", [.command]),
            ("Darstellung", "Alles zeigen", "9", [.command]),
            ("Darstellung", "Seitenleiste", "s", [.command, .control]),
            ("Darstellung", "Vollbild", "f", [.command, .control]),
        ]
        var missing: [String] = []
        for (top, title, key, mods) in expected {
            guard let item = find(top, title) else { missing.append("\(top) > \(title) fehlt"); continue }
            let itemMods = item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control])
            if item.keyEquivalent.lowercased() != key || (!key.isEmpty && itemMods != mods) {
                missing.append("\(top) > \(title) hat Kürzel „\(item.keyEquivalent)“")
            }
        }
        check("S-025 alle Befehle mit ihren Kürzeln stehen in der Menüleiste, auf Deutsch", missing.isEmpty,
              missing.joined(separator: "; "))
    }

    /// Jedes SF Symbol, das die App zeigt, gibt es auf diesem macOS (sonst bliebe die Stelle leer).
    /// Die Liste entsteht aus dem Quellcode: grep nach systemImage/systemName.
    private static func symbols() {
        let names = ["rectangle.dashed", "tablecells", "calendar.day.timeline.left", "rectangle.split.3x1", "airplane", "calendar",
                     "folder", "point.3.connected.trianglepath.dotted", "square.and.pencil", "gearshape", "rectangle.on.rectangle",
                     "exclamationmark.triangle.fill", "info.circle", "link", "photo", "photo.badge.exclamationmark", "plus",
                     "sidebar.left", "square.on.square", "text.alignleft", "rectangle.split.1x2", "arrow.up.forward.square",
                     "questionmark.square.dashed", "lock.fill", "tray", "tray.fill", "chevron.right", "xmark", "note.text",
                     "arrow.up.right", "scribble.variable", "scribble", "music.note", "play.fill", "pause.fill",
                     "exclamationmark.triangle", "checkmark", "exclamationmark.circle.fill", "sidebar.right",
                     "eyedropper", "doc.on.doc"] + BoardSymbol.all.map(\.name)
                     + DrawTool.allCases.map(\.symbol)
            + BoardCanvasView.Tool.allCases.map(\.symbol)
        let missing = names.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check("alle SF Symbols vorhanden", missing.isEmpty, missing.joined(separator: ", "))
    }

    // MARK: Ordnen (S-031 bis S-038)

    private static func organize(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Ordnen-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Ordnen-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 200, zoom: 1))
        undo.removeAllActions()
        canvas.confirm = { _, _ in true }
        func type(_ text: String) {
            guard let view = canvas.window?.firstResponder as? NSTextView else { return }
            view.insertText(text, replacementRange: view.selectedRange())
        }
        func text(_ t: String, _ x: Double, _ y: Double, w: Double = 160, h: Double = 60) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = t
            card.zIndex = CardGeometry.frontZ(canvas.items)
            context.insert(card)
            card.board = home
            canvas.reloadCards()
            return card
        }
        func center(_ card: Card) -> CGPoint { CGPoint(x: card.x + card.width / 2, y: card.y + card.height / 2) }

        // S-031 Werkzeugleiste: Klick legt in die Mitte, Ablegen dort, wo losgelassen wird.
        let before = canvas.cardCount
        canvas.use(.text)
        type("Aus der Werkzeugleiste")
        let fromTool = canvas.editingID.flatMap { canvas.card($0) }
        canvas.endEditing()
        check("S-031 Klick auf „Text“ legt eine Textkarte in die Mitte, gleich zum Tippen",
              canvas.cardCount == before + 1 && fromTool.map { abs(center($0).x - 300) < 120 && abs(center($0).y - 200) < 80 } == true)
        check("S-031 Ablegen aus der Werkzeugleiste legt die Karte an die Ablagestelle",
              canvas.handleInternalDrop(BoardCanvasView.Tool.column.dragString, at: CGPoint(x: 900, y: 600))
              && canvas.cards.values.contains { $0.kind == .column && abs(center($0).x - 900) < 2 })
        canvas.endEditing()
        for card in canvas.cards.values { context.delete(card) }
        canvas.reloadCards()

        // S-032 Unterboards
        canvas.use(.board)
        type("Norwegen")
        canvas.endEditing()
        let boardCard = canvas.cards.values.first { $0.kind == .board }
        let child = boardCard.flatMap { canvas.target(of: $0) }
        check("S-032 Werkzeug „Board“ legt ein Unterboard mit Namen an",
              child?.name == "Norwegen" && child?.isNested == true && model.children(of: home).map(\.uid) == [child?.uid].compactMap { $0 })
        check("S-032 Unterboards stehen nicht oben in der Seitenleiste", !model.topBoards().contains { $0.uid == child?.uid })
        guard let boardCard, let child else { return }
        click(canvas, at: canvas.viewPoint(ofCanvas: center(boardCard)), clicks: 2)
        let opened = await waitFor { canvas.board?.uid == child.uid }
        check("S-032 Doppelklick öffnet das Unterboard", opened && model.selectedBoard == child.uid)
        check("S-032 Pfadleiste zeigt den Weg", model.path(to: child).map(\.name) == ["Ordnen-Test", "Norwegen"]
              && MenuState.shared.canGoUp && model.expandedBoards.contains(home.uid))
        canvas.createTextCard(at: CGPoint(x: 0, y: 0))
        type("Fjorde")
        canvas.endEditing()
        key(canvas, code: 126, flags: [.command, .numericPad, .function])
        let back = await waitFor { canvas.board?.uid == home.uid }
        check("S-032 ⌘↑ geht zum Board darüber", back)
        check("S-032 Board-Karte zeigt Namen und Zahl der Karten",
              canvas.accessibilityLabelText(of: boardCard) == "Board Norwegen, 1 Karte")
        var asked = false
        canvas.confirm = { _, _ in asked = true; return false }
        canvas.select([boardCard.uid])
        key(canvas, code: 51)
        check("S-032 Löschen einer Board-Karte mit Inhalt fragt nach; „Abbrechen“ lässt sie liegen",
              asked && canvas.card(boardCard.uid) != nil)
        canvas.confirm = { _, _ in true }
        key(canvas, code: 51)
        check("S-032 nach „Löschen“ ist das Unterboard weg", canvas.card(boardCard.uid) == nil && model.children(of: home).isEmpty)
        undo.undo()
        check("S-032 ⌘Z holt die Board-Karte samt Unterboard zurück",
              canvas.card(boardCard.uid) != nil && model.children(of: home).map(\.uid) == [child.uid]
              && child.cards.contains { $0.text == "Fjorde" })

        // S-033 Verknüpfung
        let shortcut = canvas.createShortcut(to: child.uid, near: boardCard.uid)
        check("S-033 „Verknüpfung erstellen“ legt eine Verknüpfungskarte an",
              shortcut.map { $0.kind == .shortcut && canvas.accessibilityLabelText(of: $0) == "Verknüpfung zu Norwegen" } == true)
        if let shortcut {
            canvas.select([shortcut.uid])
            key(canvas, code: 51)
            check("S-033 Löschen der Verknüpfung lässt das Board unberührt", canvas.card(boardCard.uid) != nil && model.board(child.uid) != nil)
            undo.undo()
            canvas.select([boardCard.uid])
            _ = await canvas.duplicateSelection()
            let copy = canvas.selection.first.flatMap { canvas.card($0) }
            check("S-033 Duplizieren einer Board-Karte ergibt eine Verknüpfung", copy?.kind == .shortcut && copy?.refBoard == child.uid)
            undo.undo()
            canvas.select([boardCard.uid])
            key(canvas, code: 51)
            check("S-033 ist das Board gelöscht, zeigt die Verknüpfung „Board gelöscht“",
                  canvas.accessibilityLabelText(of: shortcut) == "Verknüpfung, Board gelöscht")
            undo.undo()
        }

        // S-034 Karten auf eine Board-Karte ziehen
        let mover = text("Ins Unterboard", 600, 100)
        canvas.select([mover.uid])
        drag(canvas, canvasFrom: center(mover), to: center(boardCard))
        check("S-034 Ziehen auf eine Board-Karte verschiebt die Karte dorthin",
              mover.board?.uid == child.uid && canvas.card(mover.uid) == nil)
        undo.undo()
        check("S-034 ⌘Z holt sie zurück", mover.board?.uid == home.uid && canvas.card(mover.uid) != nil)
        canvas.select([mover.uid])
        canvas.moveSelection(to: child.uid)
        check("S-034 „In Board legen“ legt sie ebenso dorthin", mover.board?.uid == child.uid)
        undo.undo()

        // S-035 Spalten
        guard let column = canvas.createColumn(at: CGPoint(x: 300, y: 500)) else { return check("S-035 Spalte anlegen", false) }
        type("Ideen")
        canvas.endEditing()
        let first = text("Erste", 700, 400, h: 60), second = text("Zweite", 700, 520, h: 80)
        canvas.select([first.uid])
        drag(canvas, canvasFrom: center(first), to: CGPoint(x: column.x + 100, y: column.y + 60))
        canvas.select([second.uid])
        drag(canvas, canvasFrom: center(second), to: CGPoint(x: column.x + 100, y: first.y + first.height + 5))
        check("S-035 Karten in der Spalte liegen in ihrer Reihenfolge untereinander, so breit wie die Spalte",
              first.columnUID == column.uid && second.columnUID == column.uid && first.order == 0 && second.order == 1
              && first.x == column.x + ColumnLayout.padding && first.width == ColumnLayout.memberWidth(columnWidth: column.width)
              && second.y == first.y + first.height + ColumnLayout.gap,
              "Erste \(first.order) \(first.x) Zweite \(second.order) \(second.y)")
        check("S-035 die Spalte wächst mit", abs(column.height - (second.y + second.height + ColumnLayout.padding - column.y)) < 0.5)
        canvas.select([second.uid])
        drag(canvas, canvasFrom: center(second), to: CGPoint(x: column.x + 100, y: first.y + 5))
        check("S-035 innerhalb der Spalte ziehen ordnet um", second.order == 0 && first.order == 1)
        let oldX = first.x
        canvas.select([column.uid])
        drag(canvas, canvasFrom: CGPoint(x: column.x + 30, y: column.y + 15), to: CGPoint(x: column.x + 130, y: column.y + 15))
        check("S-035 Spalte bewegen nimmt ihre Karten mit", abs(first.x - oldX - 100) < 0.5 && first.columnUID == column.uid)
        let columnHeight = column.height
        canvas.select([first.uid])
        drag(canvas, canvasFrom: center(first), to: CGPoint(x: column.x + column.width + 300, y: column.y))
        check("S-035 herausziehen legt die Karte frei auf die Fläche", first.columnUID == nil && column.height < columnHeight)
        undo.undo()
        check("S-035 ⌘Z legt sie zurück in die Spalte", first.columnUID == column.uid && abs(column.height - columnHeight) < 0.5)

        // S-036 Fach „Unsortiert“
        model.inboxOpen = true
        _ = await waitFor { model.inboxFrame.width > 0 }
        let loose = text("Später einordnen", 500, 250)
        canvas.select([loose.uid])
        if let window = canvas.window, let content = window.contentView {
            let g = CGPoint(x: model.inboxFrame.midX, y: model.inboxFrame.midY)
            let target = canvas.convert(CGPoint(x: g.x, y: content.bounds.height - g.y), from: nil)
            let start = canvas.viewPoint(ofCanvas: center(loose))
            drag(canvas, from: start, by: CGSize(width: target.x - start.x, height: target.y - start.y))
        }
        check("S-036 Karte aufs Fach ziehen legt sie in „Unsortiert“",
              loose.inInbox && canvas.card(loose.uid) == nil && canvas.inboxCards.map(\.uid) == [loose.uid],
              "Fach \(model.inboxFrame)")
        model.saveNow()
        let stored = CardHistory.card(loose.uid, in: context)
        check("S-036 der Inhalt bleibt gespeichert", stored?.inInbox == true && !context.hasChanges)
        check("S-036 jedes Board hat sein eigenes Fach", child.cards.allSatisfy { !$0.inInbox })
        canvas.takeFromInbox(loose.uid, at: CGPoint(x: 400, y: 300))
        check("S-036 herausnehmen legt sie auf die Fläche", !loose.inInbox && canvas.card(loose.uid) != nil
              && abs(center(loose).x - 400) < 0.5)
        model.inboxOpen = false

        // S-037 Reihenfolge und Fixieren
        let low = text("Unten", 1000, 100), high = text("Oben", 1040, 120)
        canvas.select([low.uid])
        key(canvas, code: 126, flags: [.command, .option, .numericPad, .function])
        check("S-037 ⌥⌘↑ holt nach vorne", low.zIndex > high.zIndex)
        key(canvas, code: 125, flags: [.command, .option, .shift, .numericPad, .function])
        check("S-037 ⌥⌘⇧↓ legt ganz nach hinten", low.zIndex < (canvas.cards.values.filter { $0.uid != low.uid }.map(\.zIndex).min() ?? 0))
        undo.undo()
        canvas.select([high.uid])
        canvas.toggleLock()
        let lockedRect = CGRect(x: high.x, y: high.y, width: high.width, height: high.height)
        drag(canvas, canvasFrom: CGPoint(x: high.x + 20, y: high.y + 20), to: CGPoint(x: high.x + 220, y: high.y + 220))
        key(canvas, code: 124)
        canvas.select([high.uid])
        key(canvas, code: 51)
        check("S-037 eine fixierte Karte lässt sich nicht ziehen, verschieben oder löschen",
              high.locked && canvas.card(high.uid) != nil
              && CGRect(x: high.x, y: high.y, width: high.width, height: high.height) == lockedRect
              && canvas.accessibilityLabelText(of: high) == "Textkarte: Oben, fixiert")
        canvas.toggleLock()
        check("S-037 „Fixierung lösen“", !high.locked)

        // S-038 ⌥-Ziehen
        let original = text("Original", 1300, 100)
        let originalRect = CGRect(x: original.x, y: original.y, width: original.width, height: original.height)
        let count = canvas.cardCount
        canvas.select([original.uid])
        drag(canvas, canvasFrom: center(original), to: CGPoint(x: center(original).x + 200, y: center(original).y + 50), flags: .option)
        let copied = await waitFor { canvas.cardCount == count + 1 }
        let copy = canvas.cards.values.first { $0.text == "Original" && $0.uid != original.uid }
        check("S-038 ⌥-Ziehen lässt das Original liegen und legt eine Kopie ab",
              copied && CGRect(x: original.x, y: original.y, width: original.width, height: original.height) == originalRect
              && copy.map { abs($0.x - original.x - 200) < 0.5 && canvas.selection == [$0.uid] } == true)
        undo.undo()
        check("S-038 ein Schritt für ⌘Z", canvas.cardCount == count)

        // Aufräumen beim Start: gelöschte Unterboards verschwinden samt Inhalt.
        canvas.select([boardCard.uid])
        key(canvas, code: 51)
        undo.removeAllActions()
        model.saveNow()
        model.removeOrphanBoards()
        check("S-032 beim Start werden gelöschte Unterboards aufgeräumt", model.board(child.uid) == nil)
        canvas.confirm = { _, _ in false }
    }

    // MARK: Sicherung (S-027, S-028)

    private static func backup(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let folder = URL(fileURLWithPath: "/tmp/Pinnwerk-Selbsttest-Sicherung-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        model.saveNow()
        let originalBoards = model.boards().map(\.uid)
        let originalNames = model.boards().map(\.name)
        let cards = { (try? context.fetch(FetchDescriptor<Card>()))?.count ?? 0 }
        let originalCards = cards()
        func imagesPresent() -> Int {
            ((try? context.fetch(FetchDescriptor<Card>())) ?? []).filter { $0.kind == .image && model.images.exists($0.imageFile) }.count
        }
        let originalImages = imagesPresent()

        // S-027 exportieren
        let file = folder.appending(path: Backup.suggestedName())
        let saved = await model.exportBackup(to: file)
        check("S-027 Sicherung exportieren schreibt die Datei", saved && FileManager.default.fileExists(atPath: file.path))
        check("S-027 Hinweis „Sicherung gespeichert“ mit „Im Finder zeigen“",
              model.notice == "Sicherung gespeichert" && model.noticeReveal == file)

        // S-028 kaputte Datei: abgelehnt, nichts verändert
        let broken = folder.appending(path: "kaputt.pinnwerk-backup")
        try? Data("keine Sicherung".utf8).write(to: broken)
        let none = await model.openBackup(broken)
        check("S-028 eine kaputte Datei wird mit verständlicher Meldung abgelehnt",
              none == nil && model.importRequest == nil && model.notice?.hasPrefix("Diese Datei ist keine Pinnwerk-Sicherung") == true
              && model.boards().map(\.uid) == originalBoards && cards() == originalCards)

        // S-028 Hinzufügen
        guard let request = await model.openBackup(file) else { return check("S-028 Sicherung öffnen", false) }
        check("S-028 das Sheet nennt Boards und Karten", model.importRequest?.id == request.id
              && request.opened.manifest.boards.count == originalBoards.count && request.opened.manifest.cardCount == originalCards,
              "\(request.opened.manifest.boards.count) Boards, \(request.opened.manifest.cardCount) Karten")
        let added = await model.performImport(request, mode: .add)
        check("S-028 „Hinzufügen“ hängt alle Boards an, Vorhandenes bleibt",
              added && model.boards().count == 2 * originalBoards.count && cards() == 2 * originalCards
              && Array(model.boards().map(\.uid).prefix(originalBoards.count)) == originalBoards,
              "\(model.boards().count) Boards, \(cards()) Karten")
        check("S-028 danach ist das erste eingelesene Board ausgewählt, Sheet zu, Hinweis da",
              model.selectedBoard == model.boards()[originalBoards.count].uid && model.importRequest == nil
              && model.notice == "\(originalBoards.count) Boards importiert", model.notice ?? "kein Hinweis")
        check("S-028 eingelesene Bilder sind als eigene Dateien da", imagesPresent() == 2 * originalImages,
              "\(imagesPresent()) statt \(2 * originalImages)")

        // S-028 Ersetzen: vorher automatische Sicherung, danach genau der Stand der Datei
        try? FileManager.default.removeItem(at: Store.automaticBackupsURL)
        guard let again = await model.openBackup(file) else { return check("S-028 Sicherung erneut öffnen", false) }
        canvas.undoManager?.registerUndo(withTarget: canvas) { _ in }
        let replaced = await model.performImport(again, mode: .replace)
        let safety = (try? FileManager.default.contentsOfDirectory(at: Store.automaticBackupsURL, includingPropertiesForKeys: nil)) ?? []
        check("S-028 vor „Ersetzen“ legt die App automatisch eine Sicherung an",
              safety.count == 1 && safety.first?.lastPathComponent.hasPrefix("Vor dem Ersetzen ") == true
              && model.noticeReveal?.lastPathComponent == safety.first?.lastPathComponent)
        if let first = safety.first, let opened = try? Backup.open(first) {
            check("S-028 die automatische Sicherung enthält den Stand vor dem Ersetzen",
                  opened.manifest.boards.count == 2 * originalBoards.count)
            opened.discard()
        }
        check("S-028 „Ersetzen“ ergibt genau die Boards der Sicherung, mit ihren IDs",
              replaced && model.boards().map(\.uid) == originalBoards && model.boards().map(\.name) == originalNames
              && cards() == originalCards, "\(model.boards().count) Boards, \(cards()) Karten")
        check("S-028 Bilder sind nach „Ersetzen“ da", imagesPresent() == originalImages)
        _ = await waitFor { canvas.board?.uid == model.selectedBoard }
        let shown = model.board(model.selectedBoard)?.cards.filter { !$0.isDeleted }.count ?? -1
        check("S-028 die Fläche zeigt die eingelesenen Karten", canvas.cardCount == shown && canvas.board === model.board(model.selectedBoard),
              "\(canvas.cardCount) statt \(shown)")
        check("S-028 nach dem Einlesen ist nichts mehr zu widerrufen", canvas.undoManager?.canUndo == false)

        // Nach einem Neustart (neuer Container auf derselben Datei) ist alles da.
        if let reopened = try? PinnwerkStore.container(at: Store.url) {
            let ctx = ModelContext(reopened)
            let boards = (try? ctx.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)])))?.map(\.uid) ?? []
            check("S-028 der eingelesene Stand ist gespeichert", boards == originalBoards)
        }
    }

    // MARK: Auswahl, Widerrufen, Kopieren (S-021 bis S-026)

    private static func editing(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Bearbeiten-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Bearbeiten-Test: Fläche und Widerrufen bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 200, zoom: 1))
        func make(_ text: String, _ x: Double, _ y: Double) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: 160, height: 60)
            card.text = text
            context.insert(card)
            card.board = home
            return card
        }
        let a = make("A", 100, 100), b = make("B", 300, 100), c = make("C", 100, 300)
        canvas.reloadCards()
        undo.removeAllActions()

        // S-021 Auswahlrahmen, ⇧-Klick, ⌘A, Esc
        let from = canvas.viewPoint(ofCanvas: CGPoint(x: 80, y: 80))
        drag(canvas, from: from, by: CGSize(width: 300, height: 60))
        check("S-021 der Auswahlrahmen wählt jede Karte, die er berührt", canvas.selection == [a.uid, b.uid],
              "\(canvas.selection.count) ausgewählt")
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 120, y: 320)), flags: .shift)
        check("S-021 ⇧-Klick fügt eine Karte hinzu", canvas.selection == [a.uid, b.uid, c.uid])
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 120, y: 320)), flags: .command)
        check("S-021 ⌘-Klick nimmt sie wieder heraus", canvas.selection == [a.uid, b.uid])
        key(canvas, code: 53)
        check("S-021 Esc hebt die Auswahl auf", canvas.selection.isEmpty)
        NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: canvas, from: nil)
        check("S-021 ⌘A wählt alle Karten aus", canvas.selection == [a.uid, b.uid, c.uid])

        // S-021/S-022 Mehrere bewegen: ein einziger Schritt
        canvas.select([a.uid, b.uid])
        let drag1 = canvas.viewPoint(ofCanvas: CGPoint(x: 120, y: 120))
        drag(canvas, from: drag1, by: CGSize(width: 40, height: 20))
        check("S-021 Ziehen bewegt alle ausgewählten Karten", a.x == 140 && b.x == 340 && a.y == 120)
        check("S-022 das Menü nennt den Schritt „Bewegen“", undo.undoMenuItemTitle.contains("Bewegen"), undo.undoMenuItemTitle)
        print("INFO Menütitel zum Widerrufen: \(undo.undoMenuItemTitle)")
        undo.undo()
        check("S-022 ein ⌘Z bringt beide Karten zurück", a.x == 100 && b.x == 300 && a.y == 100)
        undo.redo()
        check("S-022 ⇧⌘Z wiederholt das Bewegen", a.x == 140 && b.x == 340)
        key(canvas, code: 124, flags: .shift)  // ⇧→ um 10
        check("S-021 Pfeiltasten bewegen alle ausgewählten Karten", a.x == 150 && b.x == 350)
        undo.undo()
        check("S-022 Bewegen mit der Tastatur lässt sich widerrufen", a.x == 140 && b.x == 340)

        // S-022 Größe ändern, Bearbeiten, Anlegen, Löschen
        canvas.select([c.uid])
        key(canvas, code: 124, flags: [.option, .shift])
        check("Größe ändern mit ⌥⇧-Pfeil", c.width == 170)
        undo.undo()
        check("S-022 Größe ändern lässt sich widerrufen", c.width == 160)
        canvas.beginEditing(c.uid)
        (canvas.window?.firstResponder as? NSTextView)?.insertText(" und mehr", replacementRange: NSRange(location: 1, length: 0))
        (canvas.window?.firstResponder as? NSTextView)?.insertText("!", replacementRange: NSRange(location: 10, length: 0))
        canvas.endEditing()
        check("Text bearbeitet", c.text == "C und mehr!", c.text)
        undo.undo()
        check("S-022 das ganze Bearbeiten ist ein Schritt", c.text == "C", c.text)
        undo.redo()
        check("S-022 Wiederholen bringt den Text zurück", c.text == "C und mehr!")
        canvas.createTextCard(at: CGPoint(x: 500, y: 300))
        let newID = canvas.editingID
        (canvas.window?.firstResponder as? NSTextView)?.insertText("Neu", replacementRange: NSRange(location: 0, length: 0))
        canvas.endEditing()
        check("S-022 Anlegen und Tippen ergeben den Schritt „Neue Textkarte“", undo.undoActionName == "Neue Textkarte", undo.undoActionName)
        undo.undo()
        check("S-022 widerrufen entfernt die neue Karte", newID.flatMap(canvas.card) == nil && canvas.cardCount == 3)
        canvas.select([a.uid, b.uid])
        let ids = [a.uid, b.uid]
        canvas.deleteSelection()
        undo.undo()
        let back = ids.compactMap { CardHistory.card($0, in: context) }
        check("S-022 gelöschte Karten kommen mit ⌘Z zurück, gleiche ID und Lage",
              back.count == 2 && canvas.cardCount == 3 && back.contains { $0.text == "A" && $0.x == 140 })

        // S-022 Bildkarte löschen und widerrufen: Bild ist wieder sichtbar
        let photo = URL(fileURLWithPath: "/tmp/Pinnwerk-edit-\(UUID().uuidString).jpg")
        TestImages.write(to: photo, width: 600, height: 400, hue: 0.7)
        let imported = await canvas.importImages([photo], at: CGPoint(x: 600, y: 120))
        try? FileManager.default.removeItem(at: photo)
        check("S-022 „Bild hinzufügen“ ist ein Schritt", undo.undoActionName == "Bild hinzufügen", undo.undoActionName)
        if let image = imported.first {
            let file = image.imageFile
            canvas.select([image.uid])
            canvas.deleteSelection()
            undo.undo()
            let restored = canvas.card(image.uid)
            _ = await waitFor { canvas.loadedImageStep(image.uid) > 0 }
            check("S-022 ein gelöschtes Bild ist nach ⌘Z wieder sichtbar", restored?.imageFile == file
                  && model.images.exists(file) && canvas.loadedImageStep(image.uid) > 0 && !canvas.isImageMissing(image.uid),
                  "Karte: \(restored != nil), Datei: \(model.images.exists(file)), Stufe: \(canvas.loadedImageStep(image.uid)), fehlt: \(canvas.isImageMissing(image.uid))")
        }

        // S-023 Kopieren und Einsetzen (eigene Zwischenablage, die echte bleibt unberührt)
        let pb = NSPasteboard(name: NSPasteboard.Name("Pinnwerk-Selbsttest-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        canvas.select(Set([a.uid, b.uid] + imported.map(\.uid)))
        check("S-023 Kopieren schreibt die Auswahl in die Zwischenablage", canvas.writeSelection(to: pb))
        check("S-023 Text landet zusätzlich als reiner Text in der Zwischenablage",
              pb.string(forType: .string) == "A\n\nB", pb.string(forType: .string) ?? "kein Text")
        let other = model.addBoard(rename: false)
        model.rename(other.uid, to: "Einsetzen-Test")
        model.selectedBoard = other.uid
        _ = await waitFor { canvas.board?.uid == other.uid }
        canvas.window?.makeFirstResponder(canvas)
        let center = canvas.visibleCenter
        await canvas.insertContents(of: pb, at: center)
        let pasted = other.cards
        let pastedImage = pasted.first { $0.kind == .image }
        check("S-023 Einsetzen in ein anderes Board: neue Karten mit neuen IDs",
              pasted.count == 3 && Set(pasted.map(\.uid)).isDisjoint(with: [a.uid, b.uid] + imported.map(\.uid)),
              "\(pasted.count) Karten: \(pasted.map(\.kindRaw)), Fläche: \(canvas.cardCount), Auswahl vorher: \(imported.count)")
        check("S-023 Bilder werden als eigene Dateien kopiert", pastedImage != nil
              && pastedImage?.imageFile != imported.first?.imageFile && model.images.exists(pastedImage?.imageFile ?? ""))
        let pa = pasted.first { $0.text == "A" }, pbCard = pasted.first { $0.text == "B" }
        check("S-023 Abstände bleiben, die Gruppe liegt in der Mitte",
              (pbCard?.x ?? 0) - (pa?.x ?? 0) == 200 && canvas.selection == Set(pasted.map(\.uid)))
        check("S-022 „Einsetzen“ ist ein Schritt", undo.undoActionName == "Einsetzen", undo.undoActionName)

        // S-022: Widerrufen auf einem anderen Board springt dorthin zurück
        model.selectedBoard = home.uid
        _ = await waitFor { canvas.board?.uid == home.uid }
        undo.undo()
        _ = await waitFor { canvas.board?.uid == other.uid }
        // Gelöschte Karten stehen bis zum Speichern noch in der Liste des Boards (isDeleted).
        let live = { other.cards.filter { !$0.isDeleted }.count }
        check("S-022 Widerrufen wechselt zum betroffenen Board", model.selectedBoard == other.uid
              && canvas.board?.uid == other.uid && live() == 0 && canvas.cardCount == 0,
              "Auswahl Board: \(model.selectedBoard == other.uid), Fläche: \(canvas.board?.uid == other.uid), \(live()) / \(canvas.cardCount) Karten")
        undo.redo()
        check("S-022 Wiederholen setzt die Karten wieder ein", live() == 3 && canvas.cardCount == 3)

        // S-024 Duplizieren
        if let one = other.cards.first(where: { $0.text == "A" && !$0.isDeleted }) {
            canvas.select([one.uid])
            let copies = await canvas.duplicateSelection()
            let copy = copies.first.flatMap(canvas.card)
            check("S-024 Kopie 20 Punkte versetzt und danach ausgewählt",
                  copy?.x == one.x + 20 && copy?.y == one.y + 20 && canvas.selection == Set(copies))
            check("S-022 „Duplizieren“ ist ein Schritt", undo.undoActionName == "Duplizieren")
            undo.undo()
            check("S-024 Duplizieren lässt sich widerrufen", copies.first.flatMap(canvas.card) == nil)
        }

        // S-023 Ausschneiden = Kopieren + Löschen, ein Schritt
        if let one = other.cards.first(where: { $0.text == "B" && !$0.isDeleted }) {
            let id = one.uid
            canvas.select([id])
            if canvas.writeSelection(to: pb) { canvas.deleteSelection(actionName: "Ausschneiden") }
            check("S-023 Ausschneiden entfernt die Karte und legt sie in die Zwischenablage",
                  canvas.card(id) == nil && pb.string(forType: .string) == "B" && undo.undoActionName == "Ausschneiden")
            undo.undo()
            check("S-023 Ausschneiden lässt sich widerrufen", canvas.card(id) != nil)
        }

        // S-026 Tastatur: ⌥-Pfeiltasten und Tab
        model.selectedBoard = home.uid
        _ = await waitFor { canvas.board?.uid == home.uid }
        canvas.window?.makeFirstResponder(canvas)
        canvas.select(Set(imported.map(\.uid)))  // das Bild liegt oben; ohne es ist A die erste Karte
        canvas.deleteSelection()
        canvas.select([])
        key(canvas, code: 124, flags: .option)
        let firstInOrder = canvas.selection.first.flatMap(canvas.card)
        check("S-026 ⌥-Pfeil ohne Auswahl wählt die erste Karte in Leserichtung", firstInOrder?.text == "A")
        key(canvas, code: 124, flags: .option)
        check("S-026 ⌥→ wählt die nächste Karte rechts", canvas.selection.first.flatMap(canvas.card)?.text == "B")
        key(canvas, code: 123, flags: .option)
        key(canvas, code: 125, flags: .option)
        check("S-026 ⌥↓ wählt die Karte darunter", canvas.selection.first.flatMap(canvas.card)?.text.hasPrefix("C") == true)
        let window = canvas.window
        key(canvas, code: 48)
        let left = window?.firstResponder !== canvas
        var cameBack = false
        for _ in 0..<12 where left {
            window?.selectNextKeyView(nil)
            if window?.firstResponder === canvas { cameBack = true; break }
        }
        check("S-026 Tab verlässt die Fläche und kommt über die Tab-Reihenfolge zurück", left && cameBack,
              "verlassen: \(left), zurück: \(cameBack)")
        undo.removeAllActions()
        model.saveNow()
    }

    // MARK: Neustart (S-013)

    private static func persistWrite(_ model: AppModel) async {
        let board = model.addBoard(rename: false)
        model.rename(board.uid, to: "Neustart-Test")
        guard await waitFor({ model.canvas?.board?.uid == board.uid }), let canvas = model.canvas else {
            check("Fläche zeigt das Board", false)
            return
        }
        let photo = URL(fileURLWithPath: "/tmp/Pinnwerk-persist-\(UUID().uuidString).jpg")
        TestImages.write(to: photo, width: 800, height: 600, hue: 0.4)
        await canvas.importImages([photo], at: CGPoint(x: 400, y: 0))
        try? FileManager.default.removeItem(at: photo)
        // Phase 11: Aufgabenliste mit Häkchen und Datum, Farbkarte mit Format.
        let tasks = Card(kind: .tasks, x: 0, y: 300, width: 240, height: TaskLayout.height(count: 2))
        tasks.items = TaskList.encode([TaskItem(text: "Streichen", done: true), TaskItem(text: "Ölen", due: persistDue, remind: false)])
        let swatch = Card(kind: .swatch, x: 300, y: 300, width: 180, height: 180)
        (swatch.swatch, swatch.swatchFormat, swatch.text) = ("#8E2C22", SwatchFormat.rgb.rawValue, "Schwedenrot")
        for card in [tasks, swatch] { model.container.mainContext.insert(card); card.board = board }
        canvas.reloadCards()
        canvas.createTextCard(at: CGPoint(x: 0, y: 0))
        (canvas.window?.firstResponder as? NSTextView)?.insertText(persistText, replacementRange: NSRange(location: 0, length: 0))
        // Sofort beenden, noch im Modus Bearbeiten und bevor das verzögerte Speichern läuft.
        check("S-013 Text getippt, Beenden noch während der Bearbeitung", canvas.editingID != nil)
    }

    private static func persistRead(_ model: AppModel) {
        let board = model.boards().first { $0.name == "Neustart-Test" }
        check("S-013 nach Neustart ist das Board da", board != nil)
        let text = board?.cards.first { $0.kind == .text }
        check("S-013 nach Neustart ist der Text vollständig da", text?.text == persistText, text?.text ?? "keine Karte")
        let image = board?.cards.first { $0.kind == .image }
        check("S-015 nach Neustart ist die Bildkarte samt Bilddatei da",
              image != nil && model.images.exists(image?.imageFile ?? ""))
        let tasks = board?.cards.first { $0.kind == .tasks }.map { TaskList.decode($0.items) } ?? []
        check("S-050 nach Neustart sind Aufgaben, Häkchen und Datum da",
              tasks.map(\.text) == ["Streichen", "Ölen"] && tasks.first?.done == true && tasks.last?.due == persistDue && tasks.last?.remind == false)
        let swatch = board?.cards.first { $0.kind == .swatch }
        check("S-052 nach Neustart ist die Farbkarte samt Format da",
              swatch?.swatch == "#8E2C22" && swatch?.swatchFormat == "rgb" && swatch?.text == "Schwedenrot")
    }

    // MARK: Kreativ (S-039 bis S-043)

    private static func creative(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Kreativ-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Kreativ-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 200, zoom: 1))
        undo.removeAllActions()
        func type(_ text: String) {
            guard let view = canvas.window?.firstResponder as? NSTextView else { return }
            view.insertText(text, replacementRange: view.selectedRange())
        }
        func text(_ t: String, _ x: Double, _ y: Double, w: Double = 160, h: Double = 60) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = t
            card.zIndex = CardGeometry.frontZ(canvas.items)
            context.insert(card)
            card.board = home
            canvas.reloadCards()
            return card
        }
        func center(_ card: Card) -> CGPoint { CGPoint(x: card.x + card.width / 2, y: card.y + card.height / 2) }
        func arrowCount() -> Int { canvas.arrows.count }

        // S-039 Notizzettel
        model.noteColor = .sand
        canvas.use(.note)
        type("Einkaufen")
        let noteID = canvas.editingID
        canvas.endEditing()
        let note = noteID.flatMap { canvas.card($0) }
        check("S-039 „Notiz“ legt einen Notizzettel in Sand an, gleich zum Schreiben",
              note?.kind == .text && note?.color == "sand" && note?.text == "Einkaufen"
              && note.map { abs($0.width - CardGeometry.noteSize.width) < 1 } == true)
        check("S-039 Anlegen und Schreiben sind ein Schritt „Neuer Notizzettel“", undo.undoActionName == "Neuer Notizzettel")
        canvas.use(.note)
        canvas.endEditing()
        check("S-039 ein leerer Notizzettel verschwindet beim Verlassen", canvas.cardCount == 1)

        // S-040 Farbe ändern, widerrufen
        let plain = text("Ohne Farbe", 0, 300)
        canvas.select([plain.uid])
        canvas.setColor(.sky)
        check("S-040 „Farbe ▸ Himmel“ färbt die Textkarte", plain.color == "sky")
        check("S-040 die Farbe merkt sich die Notiz-Farbe", model.noteColor == .sky)
        undo.undo()
        check("S-040 ⌘Z nimmt die Farbe zurück", plain.color == "")
        undo.redo()
        check("S-040 ⇧⌘Z setzt sie wieder", plain.color == "sky")
        canvas.select([plain.uid])
        canvas.setColor(nil)
        check("S-040 „Ohne Farbe“ macht wieder eine Textkarte", plain.color == "" && canvas.accessibilityLabelText(of: plain).hasPrefix("Textkarte"))
        model.noteColor = .sand

        // S-041 Pfeile ziehen
        let a = text("Anfang", 0, 0), b = text("Ziel", 400, 0), c = text("Drittes", 400, 300)
        canvas.use(.arrow)
        check("S-041 Klick auf „Pfeil“ schaltet das Werkzeug ein", model.arrowMode)
        drag(canvas, canvasFrom: center(a), to: center(b))
        let first = canvas.arrows.values.first { $0.fromCard == a.uid && $0.toCard == b.uid }
        check("S-041 Ziehen von Karte zu Karte legt einen Pfeil an", first != nil && arrowCount() == 1)
        check("S-041 als ein Schritt „Pfeil“", undo.undoActionName == "Pfeil")
        if let first, let ends = canvas.arrowEnds(first.uid) {
            check("S-041 der Pfeil beginnt und endet am Kartenrand",
                  abs(ends.0.x - (a.x + a.width + ArrowGeometry.gap)) < 1 && abs(ends.1.x - (b.x - ArrowGeometry.gap)) < 1,
                  "\(ends)")
        } else {
            check("S-041 der Pfeil beginnt und endet am Kartenrand", false)
        }
        check("S-041 das Werkzeug bleibt an für weitere Pfeile", model.arrowMode)
        drag(canvas, canvasFrom: center(a), to: CGPoint(x: 200, y: 600))
        check("S-041 Loslassen im Leeren legt keinen Pfeil an", arrowCount() == 1)
        drag(canvas, canvasFrom: center(a), to: center(b))
        check("S-041 derselbe Pfeil entsteht nicht doppelt", arrowCount() == 1)
        key(canvas, code: 53)
        check("S-041 Esc beendet das Werkzeug", !model.arrowMode)
        canvas.select([b.uid, c.uid])
        canvas.connectSelection()
        let second = canvas.arrows.values.first { $0.fromCard == b.uid && $0.toCard == c.uid }
        check("S-041 „Mit Pfeil verbinden“ verbindet zwei Karten in Leserichtung", second != nil)

        // Pfeil folgt der Karte
        let oldEnd = first.flatMap { canvas.arrowEnds($0.uid)?.1 }
        drag(canvas, canvasFrom: center(b), to: CGPoint(x: center(b).x + 100, y: center(b).y + 50))
        let newEnd = first.flatMap { canvas.arrowEnds($0.uid)?.1 }
        check("S-041 der Pfeil folgt, wenn man eine Karte verschiebt",
              oldEnd != nil && newEnd != nil && oldEnd != newEnd && b.x > 450)

        // S-042 Pfeil auswählen, färben, umkehren, löschen
        if let first, let ends = canvas.arrowEnds(first.uid) {
            let mid = CGPoint(x: (ends.0.x + ends.1.x) / 2, y: (ends.0.y + ends.1.y) / 2)
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: mid.x, y: mid.y + 3)))
            check("S-042 Klick auf den Pfeil wählt ihn aus", canvas.selection == [first.uid])
            canvas.setColor(.coral)
            check("S-042 „Farbe“ färbt den Pfeil", first.color == "coral")
            canvas.reverseSelectedArrows()
            check("S-042 „Richtung umkehren“ tauscht Anfang und Ende", first.fromCard == b.uid && first.toCard == a.uid)
            undo.undo()
            check("S-042 ⌘Z nimmt die Richtung zurück", first.fromCard == a.uid)
            canvas.select([first.uid])
            key(canvas, code: 51)
            check("S-042 ⌫ löscht nur den Pfeil", arrowCount() == 1 && canvas.card(a.uid) != nil && canvas.card(b.uid) != nil)
            undo.undo()
            check("S-042 ⌘Z holt den Pfeil zurück", arrowCount() == 2 && canvas.arrowEnds(first.uid) != nil)
            check("S-042 VoiceOver nennt den Pfeil mit seinen Karten",
                  (canvas.accessibilityChildren() as? [NSAccessibilityElement])?.contains {
                      $0.accessibilityLabel() == "Pfeil von „Anfang“ nach „Ziel“" } == true)
        }

        // Karte löschen nimmt ihre Pfeile mit; ⌘Z bringt beides zurück.
        canvas.select([b.uid])
        key(canvas, code: 51)
        check("S-041 Löschen einer Karte löscht ihre Pfeile", arrowCount() == 0 && canvas.card(b.uid) == nil)
        undo.undo()
        check("S-041 ⌘Z holt Karte und Pfeile zurück", arrowCount() == 2 && canvas.card(b.uid) != nil)

        // Kopieren: Pfeile zwischen kopierten Karten kommen mit.
        canvas.select([a.uid, b.uid])
        let copies = await canvas.duplicateSelection()
        let copiedArrow = canvas.arrows.values.first { arrow in
            copies.contains(arrow.uid) && arrow.fromCard.map(copies.contains) == true && arrow.toCard.map(copies.contains) == true
        }
        check("S-041 Duplizieren nimmt den Pfeil zwischen den Karten mit", copies.count == 3 && copiedArrow != nil && arrowCount() == 3)
        undo.undo()
        check("S-041 ⌘Z entfernt Kopien samt Pfeil", arrowCount() == 2)

        // Fach „Unsortiert“: Pfeil unsichtbar, kommt mit der Karte zurück.
        if let first {
            canvas.select([b.uid])
            canvas.moveSelectionToInbox()
            check("S-041 liegt eine Karte im Fach, ist ihr Pfeil unsichtbar", canvas.arrowEnds(first.uid) == nil && arrowCount() == 2)
            canvas.takeFromInbox(b.uid, at: CGPoint(x: 600, y: 100))
            check("S-041 zurück auf der Fläche ist er wieder da", canvas.arrowEnds(first.uid) != nil)
        }

        // S-043 Board-Farbe und Symbol
        model.setColor(.rose, of: home)
        model.setSymbol("heart", of: home)
        check("S-043 Farbe und Symbol eines Boards werden gespeichert", home.color == "rose" && home.symbol == "heart")
        model.setColor(nil, of: home)
        model.setSymbol(BoardSymbol.standard, of: home)
        check("S-043 „Automatisch“ und „Standard“ setzen zurück", home.color == "" && home.symbol == ""
              && CardColor.forBoard(raw: home.color, id: home.uid) == CardColor.automatic(for: home.uid))

        model.saveNow()
        check("S-041 Pfeile und Farben sind gespeichert", !context.hasChanges)
        model.selectedBoard = model.topBoards().first?.uid
    }

    // MARK: Zeichnen (Phase 10b, S-044 bis S-046)

    private static func drawing(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Zeichnen-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Zeichnen-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 200, zoom: 1))
        undo.removeAllActions()
        model.penColors = [:]
        func strokes() -> [Card] { canvas.cards.values.filter { $0.kind == .stroke }.sorted { $0.zIndex < $1.zIndex } }
        func typeKey(_ char: String, code: UInt16) {
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: canvas.window?.windowNumber ?? 0, context: nil,
                                           characters: char, charactersIgnoringModifiers: char, isARepeat: false,
                                           keyCode: code) else { return }
            canvas.keyDown(with: e)
        }
        let note = Card(kind: .text, x: 420, y: 40, width: 160, height: 80)
        note.text = "Darunter"
        context.insert(note)
        note.board = home
        canvas.reloadCards()

        // S-044 Zeichnen
        canvas.use(.pen)
        check("S-044 Klick auf „Stift“ schaltet das Zeichnen ein", model.drawMode && MenuState.shared.drawMode)
        canvas.chooseDrawTool(.fineliner)
        drag(canvas, canvasFrom: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 180))
        let first = strokes().first
        check("S-044 Ziehen zeichnet einen Strich mit dem Fineliner",
              strokes().count == 1 && first?.pen == "fineliner" && first?.color == "" && first.map { !$0.ink.isEmpty } == true)
        check("S-044 als ein Schritt „Zeichnen“", undo.undoActionName == "Zeichnen")
        if let first {
            let points = canvas.strokePoints(of: first)
            check("S-044 der Strich liegt dort, wo gezogen wurde",
                  points.first.map { abs($0.x - 100) < 1 && abs($0.y - 100) < 1 } == true
                  && points.last.map { abs($0.x - 300) < 1 && abs($0.y - 180) < 1 } == true, "\(points)")
        }
        check("S-044 das Zeichnen bleibt an für weitere Striche", model.drawMode)
        let noteX = note.x
        drag(canvas, canvasFrom: CGPoint(x: 450, y: 60), to: CGPoint(x: 560, y: 100))
        check("S-044 über einer Karte zeichnet man, statt sie zu verschieben", strokes().count == 2 && note.x == noteX)
        check("S-044 ein neuer Strich liegt vor der Karte", (strokes().last?.zIndex ?? 0) > note.zIndex)

        // Vorschau und Abbrechen
        let pa = canvas.viewPoint(ofCanvas: CGPoint(x: 100, y: 300)), pb = canvas.viewPoint(ofCanvas: CGPoint(x: 200, y: 320))
        if let e = mouse(.leftMouseDown, canvas, pa) { canvas.mouseDown(with: e) }
        if let e = mouse(.leftMouseDragged, canvas, pb) { canvas.mouseDragged(with: e) }
        check("S-044 beim Ziehen ist der Strich schon zu sehen", canvas.isDrawPreviewVisible)
        key(canvas, code: 53)
        if let e = mouse(.leftMouseUp, canvas, pb) { canvas.mouseUp(with: e) }
        check("S-044 Esc während des Ziehens verwirft den Strich", strokes().count == 2 && !canvas.isDrawPreviewVisible && model.drawMode)

        // S-046 Stifte und Farben
        typeKey("3", code: 20)
        check("S-046 Taste 3 wählt den Leuchtstift", model.drawTool == .highlighter)
        drag(canvas, canvasFrom: CGPoint(x: 430, y: 70), to: CGPoint(x: 560, y: 70))
        check("S-046 der Leuchtstift zeichnet in Sand", strokes().last?.pen == "highlighter" && strokes().last?.color == "sand")
        canvas.chooseDrawTool(.marker)
        canvas.choosePenColor(.coral)
        check("S-046 jeder Stift merkt sich seine Farbe", model.penColor(.marker) == .coral && model.penColor(.highlighter) == .sand)
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 120, y: 400)))
        let dot = strokes().last
        check("S-044 ein Klick macht einen Tupfer", strokes().count == 4 && dot?.pen == "marker" && dot?.color == "coral")

        // S-045 Radieren
        canvas.chooseDrawTool(.eraser)
        check("S-045 Radierer gewählt, Zeichnen bleibt an", model.drawTool == .eraser && model.drawMode)
        drag(canvas, canvasFrom: CGPoint(x: 200, y: 60), to: CGPoint(x: 200, y: 220))
        check("S-045 Ziehen über einen Strich radiert ihn", strokes().count == 3 && first.flatMap { canvas.card($0.uid) } == nil)
        check("S-045 als ein Schritt „Radieren“", undo.undoActionName == "Radieren")
        undo.undo()
        check("S-045 ⌘Z holt den Strich zurück", strokes().count == 4)
        drag(canvas, canvasFrom: CGPoint(x: 500, y: 110), to: CGPoint(x: 500, y: 118))
        check("S-045 der Radierer löscht keine Karten", canvas.card(note.uid) != nil)
        key(canvas, code: 53)
        check("S-044 Esc beendet das Zeichnen", !model.drawMode && !MenuState.shared.drawMode)

        // Auswählen, nur auf der Linie
        guard let line = strokes().first(where: { $0.pen == "fineliner" && $0.ink.count > 8 }) else {
            return check("S-044 Strich für die Auswahl gefunden", false)
        }
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 290, y: 110)))
        check("S-044 Klick ins Leere neben der Linie wählt den Strich nicht", canvas.selection.isEmpty)
        let onLine = canvas.strokePoints(of: line)[0]
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: onLine.x + 2, y: onLine.y + 2)))
        check("S-044 Klick auf die Linie wählt den Strich", canvas.selection == [line.uid])
        let oldX = line.x
        drag(canvas, canvasFrom: CGPoint(x: onLine.x + 2, y: onLine.y + 2), to: CGPoint(x: onLine.x + 52, y: onLine.y + 22))
        check("S-044 ein Strich lässt sich verschieben", abs(line.x - oldX - 50) < 1)
        canvas.select([line.uid])
        canvas.setColor(.sage)
        check("S-046 „Farbe“ färbt einen fertigen Strich", line.color == "sage")
        check("S-044 VoiceOver nennt Stift und Farbe", canvas.accessibilityLabelText(of: line) == "Strich mit Fineliner, Salbei")
        let width = line.width
        canvas.resizeSelection(dw: 40, dh: 0)
        check("S-044 Größe ändern streckt den Strich", abs(line.width - width - 40) < 1
              && abs((canvas.strokePoints(of: line).last?.x ?? 0) - (canvas.strokePoints(of: line).first?.x ?? 0) - 240) < 2)
        canvas.select([line.uid])
        let copies = await canvas.duplicateSelection()
        let copy = copies.first.flatMap { canvas.card($0) }
        check("S-044 Duplizieren kopiert den Strich samt Punkten", copy?.kind == .stroke && copy?.ink == line.ink && copy?.pen == "fineliner")
        undo.undo()

        // Pfeile verbinden keine Striche; Pfeil- und Zeichenmodus schließen sich aus.
        canvas.setArrowMode(true)
        let start = canvas.strokePoints(of: line)[0]
        drag(canvas, canvasFrom: start, to: CGPoint(x: note.x + 20, y: note.y + 20))
        check("S-041 ein Pfeil beginnt nie an einem Strich", canvas.arrows.isEmpty)
        canvas.setDrawMode(true)
        check("S-044 Zeichnen schaltet das Werkzeug „Pfeil“ aus", model.drawMode && !model.arrowMode)
        canvas.setDrawMode(false)
        check("S-044 Striche zählen nicht als Karten des Boards", BoardTree.cardCount(of: home) == 1)

        model.saveNow()
        check("S-044 Striche sind gespeichert", !context.hasChanges)
        model.penColors = [:]
        model.drawTool = .fineliner
        model.selectedBoard = model.topBoards().first?.uid
    }

    // MARK: Vorschau und Audio (S-047 bis S-049)

    /// Alles mit Attrappen: keine Anfrage ins Netz, kein echtes Spotify, kein Ton.
    private static func listening(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Hören-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }) else { return check("Hören-Test: Fläche bereit", false) }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 250, zoom: 1))
        final class Log { var urls: [URL] = []; var scripts: [String] = []; var opened: [URL] = [] }
        let log = Log()
        let player = model.player
        let defaultFetcher = canvas.previewFetcher
        defer {
            canvas.previewFetcher = defaultFetcher
            player.stop()
            player.runScript = { await MediaPlayer.osascript($0) }
            player.spotifyInstalled = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: MediaPlayer.spotifyID) != nil }
            player.openURL = { NSWorkspace.shared.open($0) }
            player.volume = 1
        }

        // S-047 Vorschau beim Hinzufügen
        canvas.previewFetcher = { url in
            log.urls.append(url)
            try? await Task.sleep(for: .milliseconds(80))
            return LinkPreview(title: "Badestelle am Nordufer", image: TestImages.pngData(width: 400, height: 220, hue: 0.5))
        }
        let link = canvas.createLinkCard(url: URL(string: "https://www.beispiel-see.de/badestelle")!)
        let loading: Bool = {
            guard let id = link?.uid, case .link(_, let domain) = canvas.layers[id]?.content else { return false }
            return domain == "Vorschau wird geladen …"
        }()
        check("S-047 beim Hinzufügen lädt die Vorschau, die Karte sagt es", canvas.isLoadingPreviews && loading)
        _ = await waitFor { !canvas.isLoadingPreviews }
        _ = await waitFor { link?.imageFile.isEmpty == false }
        let previewShown: Bool = { if let id = link?.uid, case .linkPreview = canvas.layers[id]?.content { true } else { false } }()
        check("S-047 Titel und Vorschaubild kommen, die Karte zeigt das Bild oben",
              link?.linkTitle == "Badestelle am Nordufer" && model.images.exists(link?.imageFile ?? "") && previewShown
              && link?.width == CardGeometry.linkPreviewSize.width && link?.height == CardGeometry.linkPreviewSize.height,
              "\(link?.linkTitle ?? "") \(link?.width ?? 0)×\(link?.height ?? 0)")
        check("S-047 genau eine Anfrage, nur an diese Adresse", log.urls.map(\.absoluteString) == ["https://www.beispiel-see.de/badestelle"])
        let other = model.addBoard(rename: false)
        model.selectedBoard = other.uid
        _ = await waitFor { canvas.board?.uid == other.uid }
        model.selectedBoard = home.uid
        _ = await waitFor { canvas.board?.uid == home.uid }
        check("S-047 Board öffnen lädt nichts", log.urls.count == 1 && !canvas.isLoadingPreviews)
        model.deleteBoard(other)
        model.selectedBoard = home.uid
        _ = await waitFor { canvas.board?.uid == home.uid }
        let own = canvas.createLinkCard(url: URL(string: "https://www.beispiel-see.de/kanu")!, title: "Mein Kanu", at: CGPoint(x: 0, y: 300))
        _ = await waitFor { !canvas.isLoadingPreviews }
        check("S-047 ein eigener Titel bleibt", own?.linkTitle == "Mein Kanu" && own?.imageFile.isEmpty == false, "titel=\(own?.linkTitle ?? "nil") bild=\(own?.imageFile ?? "nil") lädt=\(canvas.isLoadingPreviews)")
        let mail = canvas.createLinkCard(url: URL(string: "mailto:a@example.com")!, at: CGPoint(x: 0, y: 600))
        check("S-047 mailto-Links holen keine Vorschau", log.urls.count == 2 && !canvas.isLoadingPreviews && mail != nil)
        canvas.previewFetcher = { url in log.urls.append(url); return nil }
        let quiet = canvas.createLinkCard(url: URL(string: "https://kaputt.example.org")!, at: CGPoint(x: 300, y: 600))
        _ = await waitFor { !canvas.isLoadingPreviews }
        model.notice = nil
        check("S-047 ohne Vorschau bleibt die schlichte Linkkarte, ohne Hinweis",
              quiet?.imageFile == "" && quiet?.height == CardGeometry.linkCardSize.height && model.notice == nil)
        if let id = quiet?.uid { canvas.loadPreview(id, manual: true) }
        _ = await waitFor { model.notice != nil }
        check("S-047 „Vorschau neu laden“ sagt, wenn es keine gibt", model.notice == "Für diese Seite gibt es keine Vorschau.", model.notice ?? "")
        if let id = link?.uid, let menu = canvas.menu(for: rightClick(canvas, id)) {
            check("S-047 Kontextmenü „Vorschau neu laden“", menu.items.contains { $0.title == "Vorschau neu laden" })
        }

        // S-049 Spotify
        canvas.previewFetcher = { _ in LinkPreview(title: "Sommer am See", image: TestImages.pngData(width: 200, height: 200, hue: 0.4)) }
        player.spotifyInstalled = { true }
        player.runScript = { script in
            log.scripts.append(script)
            if script.contains("player state") { return .success("playing|spotify:track:abc123|Seebrise|12,5|200000") }
            return .success("")
        }
        let spotify = canvas.createLinkCard(url: URL(string: "https://open.spotify.com/intl-de/track/abc123?si=x")!, at: CGPoint(x: 400, y: 0))
        _ = await waitFor { !canvas.isLoadingPreviews }
        let isMedia: Bool = { if let id = spotify?.uid, case .media = canvas.layers[id]?.content { true } else { false } }()
        check("S-049 ein Spotify-Link wird eine Spotify-Karte mit Cover und Titel",
              isMedia && spotify?.width == MediaCardLayout.size.width && spotify?.linkTitle == "Sommer am See" && spotify?.imageFile.isEmpty == false)
        if let spotify {
            let button = MediaCardLayout(size: MediaCardLayout.size).playButton
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: spotify.x + button.midX, y: spotify.y + button.midY)))
            _ = await waitFor { log.scripts.contains { $0.contains("play track") } }
            check("S-049 ▶︎ sagt der Spotify-App, sie soll das Lied spielen",
                  log.scripts.contains("tell application id \"com.spotify.client\" to play track \"spotify:track:abc123\"")
                  && player.playingCard == spotify.uid, log.scripts.joined(separator: " / "))
            _ = await waitFor({ spotify.artist == "Seebrise" }, seconds: 3)
            check("S-049 Künstler und Länge kommen aus Spotify, die Karte zeigt den Fortschritt",
                  spotify.artist == "Seebrise" && spotify.duration == 200 && player.state?.position == 12.5,
                  "\(spotify.artist) \(spotify.duration)")
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: spotify.x + button.midX, y: spotify.y + button.midY)))
            _ = await waitFor { log.scripts.last?.hasSuffix("to pause") == true }
            check("S-049 ⏸ hält Spotify an", log.scripts.last?.hasSuffix("to pause") == true && player.playingCard == nil)
            player.stop()
            player.spotifyInstalled = { false }
            player.openURL = { log.opened.append($0) }
            canvas.toggleMedia(spotify.uid)
            check("S-049 ohne Spotify geht der Link im Browser auf, mit Hinweis",
                  log.opened.first?.host() == "open.spotify.com" && model.notice?.contains("nicht installiert") == true)
            player.spotifyInstalled = { true }
            player.runScript = { _ in .failure(.notPermitted) }
            canvas.toggleMedia(spotify.uid)
            _ = await waitFor { model.notice?.contains("Automation") == true }
            check("S-049 ohne Erlaubnis sagt ein Hinweis, wo man sie gibt",
                  model.notice?.contains("Automation") == true && player.playingCard == nil, model.notice ?? "")
            player.stop()
        }
        let pb = NSPasteboard(name: NSPasteboard.Name("pinnwerk-selbsttest-\(UUID().uuidString)"))
        pb.clearContents()
        pb.setString("spotify:album:1ATL5GLyefJaxhQzSPVrLX", forType: .string)
        let before = canvas.cardCount
        await canvas.insertContents(of: pb, at: CGPoint(x: 700, y: 300))
        let pastedURI = canvas.cards.values.contains { $0.linkURL == "https://open.spotify.com/album/1ATL5GLyefJaxhQzSPVrLX" }
        check("S-049 eine spotify:-Adresse wird eine Spotify-Karte", canvas.cardCount == before + 1 && pastedURI)

        // S-048 Audio
        let dir = URL(fileURLWithPath: "/tmp/Pinnwerk-selbsttest-audio-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appending(path: "Grillen am Ufer.wav")
        TestAudio.write(to: wav, seconds: 1.5)
        let picture = dir.appending(path: "Steg.png")
        TestImages.write(to: picture, width: 300, height: 200, hue: 0.6, type: .png)
        player.volume = 0
        pb.clearContents()
        pb.writeObjects([wav as NSURL, picture as NSURL])
        let beforeDrop = canvas.cardCount
        await canvas.insertContents(of: pb, at: CGPoint(x: 300, y: 300), paste: false)
        let audio = canvas.cards.values.first { $0.kind == .audio }
        check("S-048 Audiodatei und Bild zusammen gezogen: eine Audiokarte und eine Bildkarte",
              canvas.cardCount == beforeDrop + 2 && audio != nil && canvas.cards.values.contains { $0.kind == .image && $0.text == "Steg.png" })
        check("S-048 die Datei liegt kopiert im Audio-Ordner, Titel und Länge stimmen",
              model.audio.exists(audio?.mediaFile ?? "") && audio?.text == "Grillen am Ufer" && abs((audio?.duration ?? 0) - 1.5) < 0.1,
              "\(audio?.text ?? "") \(audio?.duration ?? 0)")
        if let audio {
            canvas.select([audio.uid])
            canvas.toggleMedia(audio.uid)
            check("S-048 ▶︎ spielt die Audiokarte", player.playingCard == audio.uid && (player.state?.duration ?? 0) > 1)
            _ = await waitFor({ (player.state?.position ?? 0) > 0.2 }, seconds: 2)
            check("S-048 der Fortschritt läuft mit", (player.state?.position ?? 0) > 0.2, "\(player.state?.position ?? 0)")
            let bar = MediaCardLayout(size: MediaCardLayout.size).progress
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: audio.x + bar.midX, y: audio.y + bar.midY)))
            check("S-048 Klick auf den Balken springt an die Stelle",
                  abs((player.state?.position ?? 0) - 0.75) < 0.2, "\(player.state?.position ?? 0)")
            key(canvas, code: 36)
            check("S-048 Return hält an", player.playingCard == nil && player.state?.card == audio.uid)
            key(canvas, code: 36)
            check("S-048 Return spielt weiter", player.playingCard == audio.uid)
            canvas.select([audio.uid])
            canvas.deleteSelection()
            check("S-048 Löschen hält die Wiedergabe an", player.state == nil && canvas.card(audio.uid) == nil)
            canvas.undoManager?.undo()
            let back = canvas.card(audio.uid)
            check("S-048 Widerrufen bringt die Audiokarte mit Datei zurück", back != nil && model.audio.exists(back?.mediaFile ?? ""))
        }
        let ghost = Card(kind: .audio, x: 700, y: 500, width: 300, height: 84)
        ghost.mediaFile = "\(UUID().uuidString).mp3"
        ghost.text = "Verschwunden"
        model.container.mainContext.insert(ghost)
        ghost.board = home
        canvas.reloadCards()
        let ghostMissing: Bool = { if case .media(_, _, let time, _, _, _, true) = canvas.layers[ghost.uid]?.content { time == "Datei fehlt" } else { false } }()
        model.notice = nil
        canvas.toggleMedia(ghost.uid)
        check("S-048 fehlt die Datei, sagt die Karte es, und ▶︎ gibt einen Hinweis",
              ghostMissing && model.notice == "Die Audiodatei fehlt." && player.playingCard == nil)
        let text = dir.appending(path: "notiz.txt")
        try? Data("x".utf8).write(to: text)
        model.notice = nil
        _ = await canvas.importAudio([text], at: nil)
        check("S-048 eine Datei, die kein Audio ist, wird abgelehnt", model.notice == "Diese Datei ist kein unterstütztes Audio.")
        check("S-048 VoiceOver liest Titel, Künstler und Zustand",
              canvas.accessibilityLabelText(of: ghost) == "Audio: Verschwunden, Datei fehlt")
    }

    // MARK: Planen (S-050 bis S-053)

    private static func planning(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Planen-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager,
              let center = model.reminders.center as? RecordingReminderCenter else {
            return check("Planen-Test: Fläche und Schein-Mitteilungen bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 250, zoom: 1))
        undo.removeAllActions()
        func editorView() -> NSTextView? { canvas.window?.firstResponder as? NSTextView }
        func type(_ text: String) { editorView().map { $0.insertText(text, replacementRange: $0.selectedRange()) } }
        func replaceAll(_ text: String) {
            guard let view = editorView() else { return }
            view.selectAll(nil)
            view.insertText(text, replacementRange: view.selectedRange())
        }
        func items(_ card: Card?) -> [TaskItem] { card.map { TaskList.decode($0.items) } ?? [] }
        func rows(_ card: Card?) -> [TaskRow] {
            guard let id = card?.uid, case .tasks(let rows) = canvas.layers[id]?.content else { return [] }
            return rows
        }
        func settle() async {
            model.saveNow()
            await model.reminders.settle()
        }

        // S-050 Aufgabenliste anlegen und schreiben
        let cardsBefore = canvas.cardCount
        canvas.use(.tasks)
        let listID = canvas.editingID
        let list = listID.flatMap { canvas.card($0) }
        check("S-050 „Aufgaben“ legt eine Aufgabenliste an, gleich zum Schreiben",
              list?.kind == .tasks && editorView() != nil && canvas.isEditingTasks)
        type("Zelt")
        type("\n")
        type("Kocher\nLampe")
        check("S-050 jede Zeile wird eine Aufgabe, die Karte wächst mit",
              list?.height == TaskLayout.height(count: 3), "\(list?.height ?? 0)")
        canvas.endEditing()
        check("S-050 nach dem Schreiben stehen drei offene Aufgaben in der Liste",
              items(list).map(\.text) == ["Zelt", "Kocher", "Lampe"] && items(list).allSatisfy { !$0.done })
        check("S-050 Anlegen und Schreiben sind ein Schritt „Neue Aufgabenliste“", undo.undoActionName == "Neue Aufgabenliste")

        // S-050 Abhaken mit einem Klick auf den Kreis
        if let list {
            let check1 = TaskLayout(width: list.width, count: 3).checks[1]
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: list.x + check1.midX, y: list.y + check1.midY)))
        }
        check("S-050 Klick auf den Kreis hakt die Aufgabe ab", items(list).map(\.done) == [false, true, false])
        check("S-050 Abhaken ist ein Schritt „Aufgabe erledigt“", undo.undoActionName == "Aufgabe erledigt")
        check("S-050 erledigt: Häkchen und durchgestrichen auf der Karte", rows(list).map(\.done) == [false, true, false])
        undo.undo()
        check("S-050 ⌘Z öffnet die Aufgabe wieder", items(list).map(\.done) == [false, false, false])
        if let list {
            click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: list.x + list.width - 40, y: list.y + 26)))
        }
        check("S-050 ein Klick neben den Kreis hakt nichts ab", items(list).allSatisfy { !$0.done })

        // S-050 Bearbeiten behält Häkchen und Datum an ihrer Aufgabe
        if let id = listID { canvas.toggleTask(id, index: 0) }
        let kocherID = items(list).dropFirst().first?.id
        if let id = listID { canvas.beginEditing(id) }
        check("S-050 Bearbeiten zeigt eine Aufgabe pro Zeile", editorView()?.string == "Zelt\nKocher\nLampe", editorView()?.string ?? "")
        replaceAll("Zelt\nGaskocher\n\nLampe")
        canvas.endEditing()
        check("S-050 leere Zeilen fallen weg, Häkchen und Kennung bleiben",
              items(list).map(\.text) == ["Zelt", "Gaskocher", "Lampe"] && items(list).first?.done == true
              && items(list).dropFirst().first?.id == kocherID && list?.height == TaskLayout.height(count: 3))
        check("S-050 Bearbeiten ist ein Schritt „Aufgaben bearbeiten“", undo.undoActionName == "Aufgaben bearbeiten")
        canvas.use(.tasks)
        canvas.endEditing()
        check("S-050 eine leere Aufgabenliste verschwindet beim Verlassen", canvas.cardCount == cardsBefore + 1)
        if let list {
            check("S-050 VoiceOver liest den Stand und bietet „Abhaken“",
                  canvas.accessibilityLabelText(of: list) == "Aufgabenliste, 1 von 3 erledigt"
                  && canvas.accessibilityActionNames(of: list).contains("Abhaken: Gaskocher"),
                  canvas.accessibilityLabelText(of: list))
            canvas.select([list.uid])
            let before = list.height
            canvas.resizeSelection(dw: 80, dh: 200)
            check("S-050 Größe ändern ändert nur die Breite", list.width == TaskLayout.width + 80 && list.height == before,
                  "\(list.width)×\(list.height)")
        }

        // S-051 Fälligkeit und Erinnerung
        guard let listID else { return }
        center.granted = .notAsked
        center.answer = true
        var current = items(list)
        current[1].due = Date.now.addingTimeInterval(3600)
        canvas.setTaskItems(listID, current, name: "Fälligkeit setzen")
        await settle()
        let reminderID = "pinnwerk.task.\(current[1].id.uuidString)"
        check("S-051 beim ersten Datum fragt Pinnwerk nach der Erlaubnis, einmal", center.requests == 1)
        check("S-051 die Erinnerung ist geplant, mit Aufgabe und Board",
              center.scheduled[reminderID]?.title == "Gaskocher" && center.scheduled[reminderID]?.body == "Board „Planen-Test“"
              && center.scheduled.count == 1, center.scheduled.keys.joined(separator: ", "))
        check("S-051 die Karte zeigt die Fälligkeit", rows(list).dropFirst().first?.due.hasPrefix("Heute") == true
              || rows(list).dropFirst().first?.due.hasPrefix("Morgen") == true, rows(list).dropFirst().first?.due ?? "")
        current[1].remind = false
        canvas.setTaskItems(listID, current, name: "Erinnerung aus")
        await settle()
        check("S-051 „Erinnern“ aus nimmt die Erinnerung weg", center.scheduled.isEmpty)
        current[1].remind = true
        canvas.setTaskItems(listID, current, name: "Erinnerung an")
        await settle()
        canvas.toggleTask(listID, index: 1)
        await settle()
        check("S-051 eine erledigte Aufgabe erinnert nicht mehr", center.scheduled.isEmpty && center.requests == 1)
        canvas.toggleTask(listID, index: 1)
        current = items(list)
        current[2].due = Date.now.addingTimeInterval(-7200)
        canvas.setTaskItems(listID, current, name: "Fälligkeit setzen")
        await settle()
        check("S-051 überfällig: rot auf der Karte, keine Erinnerung in der Vergangenheit",
              rows(list).last?.overdue == true && center.scheduled[ "pinnwerk.task.\(current[2].id.uuidString)"] == nil
              && center.scheduled.count == 1)
        check("S-051 VoiceOver sagt „überfällig“", canvas.accessibilityLabelText(of: list!).hasSuffix("1 überfällig"))

        // Schnelle Änderungen im Informationsbereich werden ein Schritt
        let firstDue = current[1].due
        for minutes in [10, 20, 30] {
            current[1].due = Date.now.addingTimeInterval(Double(minutes) * 60 + 3600)
            canvas.setTaskItems(listID, current, name: "Fälligkeit ändern", coalesce: true)
        }
        _ = await waitFor({ !canvas.hasPendingChange })
        check("S-053 schnelle Änderungen am Datum werden ein Schritt „Fälligkeit ändern“",
              undo.undoActionName == "Fälligkeit ändern", undo.undoActionName)
        undo.undo()
        check("S-053 ⌘Z setzt das Datum auf den Wert davor zurück", items(list)[1].due == firstDue)
        current = items(list)
        current[1].due = Date.now.addingTimeInterval(9000)
        canvas.setTaskItems(listID, current, name: "Fälligkeit ändern", coalesce: true)
        undo.undo()
        check("S-053 ⌘Z gleich danach widerruft auch eine noch offene Änderung", items(list)[1].due == firstDue)
        await settle()

        // Erlaubnis verweigert: ein Hinweis, einmal
        center.cancel(Array(center.scheduled.keys))
        center.granted = .denied
        model.notice = nil
        current = items(list)
        current[0].done = false
        current[0].due = Date.now.addingTimeInterval(5000)
        canvas.setTaskItems(listID, current, name: "Fälligkeit setzen")
        await settle()
        check("S-051 ohne Erlaubnis sagt ein Hinweis, wo man sie gibt",
              model.notice == "Mitteilungen für Pinnwerk sind aus. Erlaube sie in den Systemeinstellungen unter Mitteilungen.",
              model.notice ?? "kein Hinweis")
        check("S-051 ohne Erlaubnis ist nichts geplant", center.scheduled.isEmpty)
        center.granted = .allowed
        model.notice = nil

        // Klick auf eine Erinnerung öffnet das Board mit der Karte
        let other = model.addBoard(rename: false)
        model.selectedBoard = other.uid
        _ = await waitFor { canvas.board?.uid == other.uid }
        model.revealCard(listID)
        let revealed = await waitFor { canvas.board?.uid == home.uid && canvas.selection == [listID] }
        check("S-051 Klick auf die Erinnerung öffnet das Board und wählt die Liste aus", revealed)
        model.deleteBoard(other)
        model.selectedBoard = home.uid
        _ = await waitFor { canvas.board?.uid == home.uid }

        // S-052 Farbkarte
        model.inspectorOpen = false
        model.lastSwatch = "#2F6690"
        canvas.use(.swatch, at: CGPoint(x: 400, y: 0))
        let swatch = canvas.selection.first.flatMap { canvas.card($0) }
        check("S-052 „Farbe“ legt eine Farbkarte in der zuletzt gewählten Farbe an",
              swatch?.kind == .swatch && swatch?.swatch == "#2F6690" && swatch?.width == SwatchLayout.size.width)
        check("S-052 Anlegen öffnet den Informationsbereich und ist ein Schritt",
              model.inspectorOpen && undo.undoActionName == "Neue Farbkarte")
        guard let swatch else { return }
        canvas.setSwatch(swatch.uid, SwatchColor.parse("rgb(255, 0, 0)")!)
        check("S-052 ein RGB-Wert setzt die Farbe", swatch.swatch == "#FF0000" && model.lastSwatch == "#FF0000")
        check("S-052 Farbe ändern ist ein Schritt", undo.undoActionName == "Farbe ändern")
        undo.undo()
        check("S-052 ⌘Z holt die alte Farbe zurück", swatch.swatch == "#2F6690")
        undo.redo()
        canvas.setSwatchFormat(swatch.uid, .hsl)
        let value: String = { if case .swatch(_, _, _, _, let v) = canvas.layers[swatch.uid]?.content { v } else { "" } }()
        check("S-052 Format HSL zeigt den Wert als HSL", value == "hsl(0, 100%, 50%)", value)
        canvas.copySwatchValue(swatch.uid)
        check("S-052 „Farbwert kopieren“ legt den Wert im Format in die Zwischenablage",
              NSPasteboard.general.string(forType: .string) == "hsl(0, 100%, 50%)")
        let sampler = canvas.colorSampler
        canvas.colorSampler = { done in done(SwatchColor(hex: "#00FF00")) }
        canvas.sampleColor(for: swatch.uid)
        _ = await waitFor { swatch.swatch == "#00FF00" }
        canvas.colorSampler = sampler
        check("S-052 die Pipette übernimmt die aufgenommene Farbe", swatch.swatch == "#00FF00")
        canvas.beginEditing(swatch.uid)
        type("Signalgrün")
        canvas.endEditing()
        check("S-052 der Titel ändert die Größe nicht", swatch.text == "Signalgrün" && swatch.height == SwatchLayout.size.height)
        check("S-052 VoiceOver liest Name und Wert",
              canvas.accessibilityLabelText(of: swatch) == "Farbkarte Signalgrün, hsl(120, 100%, 50%)",
              canvas.accessibilityLabelText(of: swatch))
        if let menu = canvas.menu(for: rightClick(canvas, swatch.uid)) {
            let titles = menu.items.map(\.title)
            check("S-052 Kontextmenü: aufnehmen, kopieren, Format",
                  ["Titel bearbeiten", "Farbe aufnehmen", "Farbwert kopieren", "Farbformat"].allSatisfy(titles.contains))
        }

        // S-053 Informationsbereich folgt der Auswahl
        canvas.select([swatch.uid, listID])
        check("S-053 der Informationsbereich kennt die Auswahl, in Leserichtung",
              model.selectedCards == [swatch.uid, listID], "\(model.selectedCards.count)")
        canvas.select([])
        check("S-053 ohne Auswahl ist er leer", model.selectedCards.isEmpty)
        model.inspectorOpen = false
    }

    // MARK: Papierkorb und automatische Sicherung (S-054 bis S-057)

    private static func safety(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let context = model.container.mainContext
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Papierkorb-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Papierkorb-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 250, zoom: 1))
        undo.removeAllActions()
        model.emptyTrash()
        func make(_ text: String, x: Double) -> Card {
            let c = Card(kind: .text, x: x, y: 100)
            c.text = text
            context.insert(c)
            c.board = home
            return c
        }
        let a = make("Hütte am See", x: 100), b = make("Zug", x: 400)
        model.saveNow()
        canvas.reloadCards()

        // S-054 Löschen legt die Karten in den Papierkorb
        canvas.select([a.uid, b.uid])
        canvas.deleteSelection()
        var items = model.trashItems()
        check("S-054 gelöschte Karten liegen im Papierkorb", items.count == 1 && items.first?.cardCount == 2
              && items.first?.title == "Hütte am See" && items.first?.originName == "Papierkorb-Test", "\(items.count)")
        undo.undo()
        check("S-054 nach ⌘Z zeigt der Papierkorb den Eintrag nicht mehr", model.trashItems().isEmpty && canvas.card(a.uid) != nil)
        undo.redo()
        check("S-054 nach ⌘⇧Z ist der Eintrag wieder da", model.trashItems().count == 1 && canvas.card(a.uid) == nil)
        undo.undo()

        // S-055 Zurücklegen
        canvas.select([a.uid, b.uid])
        canvas.deleteSelection()
        items = model.trashItems()
        if let item = items.first {
            let result = model.restoreFromTrash(item)
            check("S-055 Zurücklegen bringt die Karten mit derselben ID auf ihr Board",
                  result?.cards == 2 && canvas.card(a.uid)?.text == "Hütte am See" && canvas.card(b.uid) != nil
                  && model.selectedBoard == home.uid && model.trashItems().isEmpty)
            check("S-055 danach dreht ⌘Z nichts zurück", !undo.canUndo)
            check("S-055 Hinweis nennt das Ergebnis", model.notice == "2 Karten sind wieder da.", model.notice ?? "–")
        } else {
            check("S-055 Zurücklegen", false, "kein Eintrag")
        }

        // Ausschneiden legt nichts in den Papierkorb
        canvas.select([b.uid])
        canvas.deleteSelection(actionName: "Ausschneiden")
        check("S-054 Ausschneiden legt nichts in den Papierkorb", model.trashItems().isEmpty)
        undo.undo()

        // Bilddateien bleiben, solange der Eintrag im Papierkorb liegt
        let photo = URL(fileURLWithPath: "/tmp/Pinnwerk-trash-\(UUID().uuidString).jpg")
        TestImages.write(to: photo, width: 300, height: 200, hue: 0.3)
        let imported = await canvas.importImages([photo], at: CGPoint(x: 700, y: 120))
        try? FileManager.default.removeItem(at: photo)
        if let image = imported.first {
            let file = image.imageFile
            canvas.select([image.uid])
            canvas.deleteSelection()
            model.saveNow()
            model.moveUnusedImagesToTrash()
            check("S-054 das Bild einer gelöschten Karte bleibt beim Aufräumen erhalten", model.images.exists(file))
            model.emptyTrash()
            model.moveUnusedImagesToTrash()
            check("S-055 nach „Papierkorb leeren“ räumt der nächste Start das Bild weg", !model.images.exists(file))
        } else {
            check("S-054 Bild für den Papierkorb-Test", false)
        }

        // S-054 Board löschen, S-055 Board zurücklegen
        let doomed = model.addBoard(rename: false)
        model.rename(doomed.uid, to: "Wird gelöscht")
        let inner = Card(kind: .text, x: 0, y: 0)
        inner.text = "Inhalt"
        context.insert(inner)
        inner.board = doomed
        let doomedID = doomed.uid
        model.saveNow()
        model.deleteBoard(doomed)
        items = model.trashItems()
        check("S-054 ein gelöschtes Board liegt im Papierkorb", model.board(doomedID) == nil
              && items.first.map { Trash.kind(of: $0) == .board && $0.title == "Wird gelöscht" && $0.cardCount == 1 } == true)
        if let item = items.first {
            model.restoreFromTrash(item)
            let back = model.board(doomedID)
            check("S-055 das Board kommt mit seinen Karten zurück und ist ausgewählt",
                  back?.cards.first?.text == "Inhalt" && model.selectedBoard == doomedID && back?.isNested == false)
        }

        // S-055 Sheet öffnet sich
        model.selectedBoard = home.uid
        _ = await waitFor({ canvas.board?.uid == home.uid })
        canvas.select([a.uid])
        canvas.deleteSelection()
        model.trashOpen = true
        let shown = await waitFor({ canvas.window?.attachedSheet != nil })
        check("S-055 „Papierkorb …“ öffnet das Sheet", shown)
        model.trashOpen = false
        _ = await waitFor({ canvas.window?.attachedSheet == nil })
        model.emptyTrash()
        check("S-055 „Papierkorb leeren“ entfernt alle Einträge", model.trashItems().isEmpty && model.trashCount() == 0)

        // S-056 Automatische Sicherung: Testläufe sichern nie von selbst und lesen keine Einstellungen
        check("S-056 Testläufe sichern nicht automatisch", !model.autoBackupEnabled
              && model.autoBackupFolder == Store.defaultAutoBackupFolder)
        let folder = Store.defaultAutoBackupFolder
        try? FileManager.default.removeItem(at: folder)
        var outcome: AutoBackup.Outcome?
        model.runAutoBackup(force: true) { outcome = $0 }
        _ = await waitFor({ outcome != nil }, seconds: 10)
        let entries = AutoBackup.entries(in: folder)
        check("S-056 „Jetzt sichern“ schreibt die heutige Sicherung", entries.first?.url.lastPathComponent == AutoBackup.fileName(for: .now)
              && entries.first?.isAutomatic == true, "\(String(describing: outcome))")
        if let url = entries.first?.url, let opened = try? Backup.open(url) {
            check("S-056 die Sicherung enthält die Boards", opened.manifest.boards.contains { $0.name == "Papierkorb-Test" })
            opened.discard()
        } else {
            check("S-056 die Sicherung lässt sich öffnen", false)
        }
        outcome = nil
        model.runAutoBackup(force: false) { outcome = $0 }
        check("S-056 ausgeschaltet läuft keine Sicherung von selbst", outcome == nil && !model.autoBackupRunning)

        // S-057 Wiederherstellen aus der Liste öffnet das Import-Sheet
        if let url = entries.first?.url {
            model.restoreAutoBackup(url)
            let sheet = await waitFor({ model.importRequest != nil })
            check("S-057 Wiederherstellen öffnet „Sicherung importieren“", sheet && model.importRequest?.name == url.deletingPathExtension().lastPathComponent)
            model.cancelImport()
            _ = await waitFor({ canvas.window?.attachedSheet == nil })
        }
    }

    // MARK: Gestalten (S-058 bis S-061)

    private static func design(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Gestalten-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager else {
            return check("Gestalten-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 300, centerY: 250, zoom: 1))
        undo.removeAllActions()
        // Zwischen zwei Schritten eine Runde der Ereignisschleife, sonst fasst ⌘Z sie zusammen.
        func settle() async { try? await Task.sleep(for: .milliseconds(30)) }

        // S-058 Hintergrund: Muster, Farbe, Bild, mit ⌘Z
        check("S-058 neues Board hat Punkte", canvas.backgroundPattern == .dots && home.background.isEmpty)
        for pattern in BoardPattern.allCases.reversed() {
            model.setBackground(of: home, pattern: pattern)
            check("S-058 Muster „\(pattern.title)“ gilt auf der Fläche", canvas.backgroundPattern == pattern && home.background == pattern.rawValue)
        }
        model.setBackground(of: home, pattern: .grid)
        await settle()
        model.setBackground(of: home, color: .some(.sky))
        check("S-058 Hintergrundfarbe gesetzt", home.backgroundColor == "sky")
        undo.undo()
        check("S-058 ⌘Z nimmt die Farbe zurück, das Muster bleibt", home.backgroundColor.isEmpty && home.background == BoardPattern.grid.rawValue)
        undo.redo()
        check("S-058 ⌘⇧Z setzt die Farbe wieder", home.backgroundColor == "sky")
        if let data = NSImage(size: NSSize(width: 64, height: 48), flipped: false, drawingHandler: { r in
            NSColor.systemTeal.setFill(); r.fill(); return true
        }).tiffRepresentation, let item = try? model.images.importData(data) {
            model.setBackground(of: home, image: item.fileName)
            let shown = await waitFor({ canvas.backgroundImageShown })
            check("S-058 Hintergrundbild erscheint auf der Fläche", shown && home.backgroundImage == item.fileName)
            model.moveUnusedImagesToTrash()
            check("S-058 Aufräumen lässt das Hintergrundbild liegen", model.images.exists(item.fileName))
            model.setBackground(of: home, image: "")
            check("S-058 Bild entfernen blendet es aus", !canvas.backgroundImageShown && home.backgroundImage.isEmpty)
        } else {
            check("S-058 Testbild anlegen", false)
        }
        // Ein anderes Board zeigt seinen eigenen Hintergrund.
        let other = model.addBoard(rename: false)
        model.selectedBoard = other.uid
        _ = await waitFor({ canvas.board?.uid == other.uid })
        check("S-058 ein anderes Board hat seinen eigenen Hintergrund", canvas.backgroundPattern == .dots && !canvas.backgroundImageShown)
        model.selectedBoard = home.uid
        _ = await waitFor({ canvas.board?.uid == home.uid })
        check("S-058 zurück auf dem Board gilt sein Hintergrund wieder", home.backgroundColor == "sky")
        model.setBackground(of: home, pattern: .dots, color: .some(nil))

        // S-059 Sticker
        let sticker = canvas.createSticker("🚀", at: CGPoint(x: 100, y: 100))
        check("S-059 Sticker angelegt", sticker?.kind == .sticker && sticker?.text == "🚀"
              && sticker?.width == StickerSet.defaultSize.width)
        await settle()
        if let sticker {
            canvas.setSticker(sticker.uid, "  🎉 Party")
            check("S-059 Emoji ändern nimmt nur das Emoji", sticker.text == "🎉" && canvas.card(sticker.uid) != nil)
            undo.undo()
            check("S-059 ⌘Z holt das alte Emoji zurück", sticker.text == "🚀" && canvas.card(sticker.uid) != nil)
            await settle()
            canvas.select([sticker.uid])
            canvas.deleteSelection()
            check("S-059 gelöschter Sticker liegt im Papierkorb", model.trashItems().first?.title == "🚀")
            await settle()
            undo.undo()
            check("S-059 ⌘Z legt ihn zurück", canvas.card(sticker.uid) != nil)
        }

        // S-060 Formen
        for shape in ShapeKind.allCases {
            let card = canvas.createShape(shape, at: CGPoint(x: 400, y: 100), edit: false)
            check("S-060 Form „\(shape.title)“ angelegt und gezeichnet", card?.kind == .shape && card?.shape == shape.rawValue
                  && card.flatMap { canvas.layers[$0.uid]?.shapePath } != nil)
        }
        if let bubble = canvas.createShape(.bubble, at: CGPoint(x: 700, y: 100), edit: true) {
            check("S-060 neue Form startet mit Texteingabe", canvas.editingID == bubble.uid)
            if let view = canvas.window?.firstResponder as? NSTextView {
                view.insertText("Hallo", replacementRange: view.selectedRange())
            }
            canvas.endEditing()
            check("S-060 Text steht in der Form, Größe bleibt", bubble.text == "Hallo"
                  && bubble.width == ShapeKind.bubble.defaultSize.width && bubble.height == ShapeKind.bubble.defaultSize.height)
            await settle()
            canvas.select([bubble.uid])
            canvas.setShape(.cloud)
            check("S-060 Form ändern behält den Text", bubble.shape == "cloud" && bubble.text == "Hallo")
            undo.undo()
            check("S-060 ⌘Z holt die alte Form zurück", canvas.card(bubble.uid)?.shape == "bubble")
            await settle()
            canvas.setColor(.rose)
            check("S-060 Formen lassen sich färben", bubble.color == "rose")
        } else {
            check("S-060 Sprechblase angelegt", false)
        }

        // S-061 Schrift
        let note = Card(kind: .text, x: 100, y: 400, width: 200, height: 60)
        note.text = "Einkaufen\nBrot\nMilch\nÄpfel"
        model.container.mainContext.insert(note)
        note.board = home
        model.saveNow()
        canvas.reloadCards()
        canvas.select([note.uid])
        let before = note.height
        await settle()
        canvas.setFont(.hand)
        check("S-061 Handschrift gesetzt, auch auf der Karte", note.font == "hand" && canvas.layers[note.uid]?.font == .hand)
        check("S-061 die Karte wächst, wenn der Text mehr Platz braucht", note.height >= before)
        undo.undo()
        check("S-061 ⌘Z holt die alte Schrift zurück", canvas.card(note.uid)?.font.isEmpty == true && canvas.layers[note.uid]?.font == .system)
        if let sticker {
            canvas.select([note.uid, sticker.uid])
            canvas.setFont(.mono)
            check("S-061 Sticker bekommen keine Schrift", note.font == "mono" && sticker.font.isEmpty)
        }
        let copied = CardSnapshot(note)
        check("S-061 Kopieren behält die Schrift", copied.font == "mono")
        undo.removeAllActions()
    }

    private static func rightClick(_ canvas: BoardCanvasView, _ id: UUID) -> NSEvent {
        let card = canvas.card(id)!
        let p = canvas.viewPoint(ofCanvas: CGPoint(x: card.x + 20, y: card.y + card.height - 20))
        return mouse(.rightMouseDown, canvas, p)!
    }

    // MARK: Ordnen und Denken (S-062 bis S-070)

    private static func structure(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Ordnen-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }), let undo = canvas.undoManager,
              let context = canvas.board?.modelContext else {
            return check("Ordnen-Test: Fläche bereit", false)
        }
        canvas.window?.makeFirstResponder(canvas)
        canvas.setViewport(Viewport(centerX: 400, centerY: 300, zoom: 1))
        undo.removeAllActions()
        func settle() async { try? await Task.sleep(for: .milliseconds(30)) }
        func editorView() -> NSTextView? { canvas.window?.firstResponder as? NSTextView }
        func type(_ text: String) { editorView().map { $0.insertText(text, replacementRange: $0.selectedRange()) } }
        func text(_ t: String, _ x: Double, _ y: Double, w: Double = 160, h: Double = 60) -> Card {
            let card = Card(kind: .text, x: x, y: y, width: w, height: h)
            card.text = t
            canvas.insertCard(card)
            return card
        }
        func onCanvas(_ kind: CardKind) -> [Card] {
            (canvas.board?.cards ?? []).filter { !$0.isDeleted && $0.modelContext != nil && $0.kind == kind && !$0.inInbox }
        }

        // S-062 Einfügen mit Verstand (eigene Zwischenablage, die echte bleibt unberührt)
        let pb = NSPasteboard(name: NSPasteboard.Name("pinnwerk-selftest-\(UUID().uuidString)"))
        func paste(_ string: String, plain: Bool = false) async -> Bool {
            pb.clearContents()
            pb.setString(string, forType: .string)
            return await canvas.insertContents(of: pb, at: CGPoint(x: 400, y: 300), plain: plain)
        }
        let tasksBefore = onCanvas(.tasks).count
        _ = await paste("- Milch\n- [x] Brot\n- Eier")
        let pastedList = onCanvas(.tasks).first { TaskList.decode($0.items).map(\.text) == ["Milch", "Brot", "Eier"] }
        check("S-062 Liste wird eine Aufgabenliste", onCanvas(.tasks).count == tasksBefore + 1 && pastedList != nil)
        check("S-062 Häkchen bleibt erhalten", pastedList.map { TaskList.decode($0.items).map(\.done) } == [false, true, false])
        await settle()
        let linksBefore = onCanvas(.link).count
        _ = await paste("https://example.com/a\nhttps://example.org/b")
        check("S-062 mehrere Adressen werden Linkkarten", onCanvas(.link).count == linksBefore + 2 && canvas.selection.count == 2)
        await settle()
        undo.undo()
        check("S-062 ⌘Z nimmt alle Linkkarten auf einmal zurück", onCanvas(.link).count == linksBefore)
        await settle()
        _ = await paste("Was\tBetrag\nZelt\t120\nKocher\t45")
        let pastedTable = onCanvas(.table).last
        check("S-062 Tabulatoren werden eine Tabelle", pastedTable.map { TableData.parse($0.text).rows.count } == 3)
        await settle()
        let textsBefore = onCanvas(.text).count
        _ = await paste("- Nur\n- Text", plain: true)
        check("S-062 „Als Text einsetzen“ macht eine Textkarte", onCanvas(.text).count == textsBefore + 1 && onCanvas(.tasks).count == tasksBefore + 1)
        pb.releaseGlobally()
        canvas.select(Set(canvas.board?.cards.filter { !$0.isDeleted && $0.kind != .arrow }.map(\.uid) ?? []))
        canvas.deleteSelection()
        await settle()

        // S-063 Automatisch anordnen
        let a = text("A", 100, 100), b = text("B", 420, 160), c = text("C", 220, 380)
        canvas.select([a.uid, b.uid, c.uid])
        canvas.arrangeSelection(.row)
        let ordered = [a, b, c].sorted { $0.x < $1.x }
        check("S-063 „In einer Reihe“ legt die Karten nebeneinander, oben bündig, mit gleichem Abstand",
              ordered.allSatisfy { $0.y == 100 } && ordered[1].x - (ordered[0].x + ordered[0].width) == Arrange.gap
              && ordered[2].x - (ordered[1].x + ordered[1].width) == Arrange.gap, "\(ordered.map { ($0.x, $0.y) })")
        await settle()
        undo.undo()
        check("S-063 ⌘Z stellt die alten Plätze wieder her", a.x == 100 && b.x == 420 && c.y == 380)
        await settle()
        canvas.select([a.uid])
        canvas.arrangeSelection(.grid)
        check("S-063 eine Karte allein: Hinweis statt Änderung", a.x == 100 && model.notice?.contains("mindestens") == true)
        // Hilfslinien beim Ziehen: Kante von B rastet an der Kante von A ein.
        canvas.snapping = true
        canvas.select([])
        b.x = 420; b.y = 300
        canvas.refreshLayer(b)
        let start = CGPoint(x: b.x + 20, y: b.y + 20)
        let pa = canvas.viewPoint(ofCanvas: start), pb2 = canvas.viewPoint(ofCanvas: CGPoint(x: start.x - (b.x - a.x) + 4, y: start.y))
        if let e = mouse(.leftMouseDown, canvas, pa) { canvas.mouseDown(with: e) }
        for i in 1...4 {
            let t = CGFloat(i) / 4
            if let e = mouse(.leftMouseDragged, canvas, CGPoint(x: pa.x + (pb2.x - pa.x) * t, y: pa.y)) { canvas.mouseDragged(with: e) }
        }
        check("S-063 beim Ziehen erscheint eine Hilfslinie", canvas.guidesVisible)
        if let e = mouse(.leftMouseUp, canvas, pb2) { canvas.mouseUp(with: e) }
        check("S-063 die Karte rastet an der Kante der anderen ein", abs(b.x - a.x) < 0.5 && !canvas.guidesVisible, "\(b.x) \(a.x)")
        await settle()
        canvas.select([])
        b.x = 420
        canvas.refreshLayer(b)
        drag(canvas, canvasFrom: CGPoint(x: b.x + 20, y: b.y + 20), to: CGPoint(x: a.x + 24, y: b.y + 20), flags: .command)
        check("S-063 mit ⌘ rastet nichts ein", abs(b.x - (a.x + 4)) < 0.5, "\(b.x)")
        canvas.snapping = false
        await settle()

        // S-065 Rahmen
        canvas.select([a.uid, c.uid])
        guard let frame = canvas.createFrame(edit: false) else { return check("S-065 Rahmen anlegen", false) }
        let frameRect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        check("S-065 der Rahmen umschließt die ausgewählten Karten und liegt ganz hinten",
              frameRect.contains(CGRect(x: a.x, y: a.y, width: a.width, height: a.height))
              && frameRect.contains(CGRect(x: c.x, y: c.y, width: c.width, height: c.height))
              && frame.zIndex < min(a.zIndex, b.zIndex, c.zIndex))
        check("S-065 Mitglieder: die Karten ganz darin", Set(canvas.frameMembers(of: frame.uid)).isSuperset(of: [a.uid, c.uid]))
        await settle()
        canvas.select([])
        let inside = CGPoint(x: frame.x + frame.width - 12, y: frame.y + frame.height - 30)
        check("S-065 innen trifft man nicht den Rahmen", canvas.topmost(at: inside) != frame.uid)
        check("S-065 an der Titelzeile fasst man ihn an", canvas.topmost(at: CGPoint(x: frame.x + 40, y: frame.y + 10)) == frame.uid)
        let ax = a.x, cy = c.y
        drag(canvas, canvasFrom: CGPoint(x: frame.x + 40, y: frame.y + 10), to: CGPoint(x: frame.x + 140, y: frame.y + 60))
        check("S-065 ziehen am Titel nimmt die Karten mit", abs(a.x - ax - 100) < 0.5 && abs(c.y - cy - 50) < 0.5, "\(a.x - ax) \(c.y - cy)")
        check("S-065 der Rahmen bleibt hinten", frame.zIndex < a.zIndex)
        await settle()
        undo.undo()
        check("S-065 ⌘Z legt Rahmen und Karten zurück", abs(a.x - ax) < 0.5 && abs(frame.x - frameRect.minX) < 0.5)
        await settle()
        // Auswahlrahmen innen wählt die Karten, nicht den Rahmen.
        drag(canvas, canvasFrom: CGPoint(x: frame.x + 12, y: frame.y + FrameGeometry.titleHeight + 4),
             to: CGPoint(x: frame.x + frame.width - 12, y: frame.y + frame.height - 12))
        check("S-065 Auswahlrahmen im Rahmen wählt nur die Karten darin", canvas.selection.contains(a.uid) && !canvas.selection.contains(frame.uid))
        canvas.beginEditing(frame.uid)
        type("Woche 1")
        canvas.endEditing()
        check("S-065 Titel des Rahmens", frame.text == "Woche 1" && undo.undoActionName == "Titel bearbeiten")
        canvas.select([frame.uid])
        canvas.deleteSelection()
        check("S-065 Rahmen löschen lässt die Karten liegen", canvas.card(a.uid) != nil && canvas.card(frame.uid) == nil)
        await settle()

        // S-064 Mindmap
        canvas.setViewport(Viewport(centerX: 1600, centerY: 300, zoom: 1))
        guard let root = canvas.createMindmap() else { return check("S-064 Mindmap anlegen", false) }
        check("S-064 Neue Mindmap: Thema im Bearbeiten, Mindmap-Modus an", canvas.editingID == root.uid && model.mindmapMode)
        type("Urlaub")
        editorView()?.doCommand(by: #selector(NSResponder.insertTab(_:)))
        _ = await waitFor({ canvas.editingID != nil && canvas.editingID != root.uid })
        let childID = canvas.editingID
        let child = childID.flatMap { canvas.card($0) }
        let rootArrows = canvas.arrows.values.filter { $0.fromCard == root.uid }
        check("S-064 Tab: Kind-Karte rechts mit Pfeil, gleich im Bearbeiten", child != nil && rootArrows.count == 1
              && rootArrows.first?.toCard == childID && (child?.x ?? 0) > root.x + root.width && root.text == "Urlaub")
        type("Strand")
        editorView()?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        _ = await waitFor({ canvas.editingID != nil && canvas.editingID != childID })
        let siblingID = canvas.editingID
        let sibling = siblingID.flatMap { canvas.card($0) }
        check("S-064 Return: Geschwister-Karte unter der ersten, am selben Elternteil",
              sibling != nil && canvas.arrows.values.contains { $0.fromCard == root.uid && $0.toCard == siblingID }
              && (sibling?.y ?? 0) > (child?.y ?? 0) && abs((sibling?.x ?? 0) - (child?.x ?? 1)) < 0.5)
        let mid = ((child?.y ?? 0) + (sibling.map { $0.y + $0.height } ?? 0)) / 2
        check("S-064 die Kinder stehen mittig zum Thema", abs(mid - (root.y + root.height / 2)) < 1, "\(mid) \(root.y + root.height / 2)")
        // ⌥↩ bleibt eine neue Zeile im Text.
        editorView()?.doCommand(by: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)))
        check("S-064 ⌥↩ beginnt eine neue Zeile", canvas.editingID == siblingID && (editorView()?.string.contains("\n") ?? false))
        canvas.endEditing()
        await settle()
        check("S-064 eine leer gelassene Karte verschwindet samt Pfeil",
              canvas.card(siblingID ?? UUID()) == nil && !canvas.arrows.values.contains { $0.toCard == siblingID })
        await settle()
        let undoName = undo.undoActionName
        undo.undo()
        check("S-064 ⌘Z nimmt die Kind-Karte samt Pfeil zurück",
              childID.flatMap { canvas.card($0) } == nil && !canvas.arrows.values.contains { $0.fromCard == root.uid },
              "\(undoName) child:\(childID.flatMap { canvas.card($0) } != nil) arrows:\(canvas.arrows.values.filter { $0.fromCard == root.uid }.count) next:\(undo.undoActionName)")
        canvas.setMindmapMode(false)
        canvas.beginEditing(root.uid)
        editorView()?.doCommand(by: #selector(NSResponder.insertTab(_:)))
        await settle()
        check("S-064 ohne Mindmap-Modus legt Tab keine Karte an", canvas.editingID == root.uid && canvas.arrows.values.allSatisfy { $0.fromCard != root.uid })
        canvas.endEditing()
        await settle()

        // S-066 Tabelle
        canvas.setViewport(Viewport(centerX: 400, centerY: 900, zoom: 1))
        guard let table = canvas.createStructured(.table) else { return check("S-066 Tabelle anlegen", false) }
        let parsed = TableData.parse(table.text)
        check("S-066 neue Tabelle mit Beispiel und Summe", parsed.rows.count == 3 && parsed.formattedSum(1) == "165"
              && table.height == TableLayout.height(rows: 3, sums: true))
        if case .table(let shown) = canvas.layers[table.uid]?.content { check("S-066 die Karte zeigt die Tabelle", shown == parsed) }
        else { check("S-066 die Karte zeigt die Tabelle", false) }
        await settle()
        canvas.beginEditing(table.uid)
        editorView()?.moveToEndOfDocument(nil)
        type("\nGaskartusche\t8,50")
        canvas.endEditing()
        check("S-066 eine Zeile mehr: Karte wächst, Summe stimmt", table.height == TableLayout.height(rows: 4, sums: true)
              && TableData.parse(table.text).formattedSum(1) == "173,50")
        await settle()
        undo.undo()
        check("S-066 ⌘Z nimmt die Zeile zurück", TableData.parse(table.text).rows.count == 3)
        await settle()

        // S-067 Zeitstrahl
        guard let timeline = canvas.createStructured(.timeline, at: CGPoint(x: 900, y: 900)) else { return check("S-067 Zeitstrahl anlegen", false) }
        if case .timeline(let entries) = canvas.layers[timeline.uid]?.content {
            check("S-067 Zeitstrahl zeigt die Einträge mit Datum", entries.count == 3 && entries.allSatisfy { $0.date != nil })
        } else { check("S-067 Zeitstrahl zeigt die Einträge mit Datum", false) }
        check("S-067 Name im Papierkorb", Trash.kindName(.timeline) == "Zeitstrahl")
        await settle()

        // S-068 Kanban
        guard let kanban = canvas.createStructured(.kanban, at: CGPoint(x: 400, y: 1300)) else { return check("S-068 Kanban anlegen", false) }
        var board = KanbanBoard.parse(kanban.text)
        check("S-068 neues Kanban mit Offen, Läuft, Fertig", board.lanes.map(\.title) == ["Offen", "Läuft", "Fertig"] && board.lanes[0].items == ["Ideen sammeln"])
        await settle()
        let layout = KanbanLayout(board: board, size: CGSize(width: kanban.width, height: kanban.height))
        let from = layout.items[0][0], target = layout.lanes[2]
        canvas.select([])
        drag(canvas, canvasFrom: CGPoint(x: kanban.x + from.midX, y: kanban.y + from.midY),
             to: CGPoint(x: kanban.x + target.midX, y: kanban.y + target.minY + 60))
        board = KanbanBoard.parse(kanban.text)
        check("S-068 ziehen schiebt die Aufgabe nach „Fertig“, die Karte bleibt liegen",
              board.lanes[0].items.isEmpty && board.lanes[2].items == ["Ideen sammeln"] && kanban.x == 400 - KanbanLayout.size(for: board).width / 2,
              kanban.text)
        check("S-068 Schritt heißt „Aufgabe verschieben“", undo.undoActionName == "Aufgabe verschieben")
        await settle()
        undo.undo()
        check("S-068 ⌘Z holt sie zurück", KanbanBoard.parse(kanban.text).lanes[0].items == ["Ideen sammeln"])
        await settle()
        canvas.beginEditing(kanban.uid)
        editorView()?.moveToEndOfDocument(nil)
        type("\nNeu\nNoch eine\nUnd noch eine")
        canvas.endEditing()
        check("S-068 mehr Einträge: Karte wächst mit", kanban.height == KanbanLayout.size(for: KanbanBoard.parse(kanban.text)).height)
        let copied = CardSnapshot(kanban)
        check("S-068 Kopieren und Sicherung behalten den Inhalt", copied.kind == .kanban && copied.text == kanban.text)
        undo.removeAllActions()

        // S-069, S-070 Vorlagen
        let boardsBefore = model.topBoards().count
        let travel = model.createBoard(from: .travel)
        check("S-069 Vorlage „Reiseplanung“ legt ein neues Board an und öffnet es",
              model.topBoards().count == boardsBefore + 1 && model.selectedBoard == travel.uid && travel.cards.count >= 5)
        _ = await waitFor({ canvas.board?.uid == travel.uid })
        check("S-069 die Fläche zeigt Rahmen, Tabelle und Zeitstrahl",
              [CardKind.frame, .table, .timeline, .tasks].allSatisfy { k in travel.cards.contains { $0.kind == k && canvas.card($0.uid) != nil } })
        for template in BoardTemplate.allCases where template != .travel { model.createBoard(from: template) }
        check("S-069 alle fünf Vorlagen", model.topBoards().count == boardsBefore + BoardTemplate.allCases.count)
        guard let saved = await model.saveBoardAsTemplate(travel, name: "Meine Reise") else { return check("S-070 Board als Vorlage sichern", false) }
        check("S-070 Vorlage liegt im Testordner für Vorlagen", saved.deletingLastPathComponent().standardizedFileURL.path == Store.templatesURL.standardizedFileURL.path
              && TemplateFile.list(in: Store.templatesURL).contains { $0.lastPathComponent == saved.lastPathComponent })
        let fromFile = await model.createBoard(fromFile: saved)
        check("S-070 aus eigener Vorlage entsteht ein neues Board mit denselben Karten",
              fromFile != nil && fromFile?.uid != travel.uid && fromFile?.cards.count == travel.cards.count && model.selectedBoard == fromFile?.uid)
        let again = await model.saveBoardAsTemplate(travel, name: "Meine Reise")
        check("S-070 gleicher Name: die neue Vorlage bekommt eine Zahl", again?.lastPathComponent == "Meine Reise 2.pinnwerk-vorlage")
        model.removeTemplate(saved)
        if let again { model.removeTemplate(again) }
        check("S-070 Vorlage entfernen", TemplateFile.list(in: Store.templatesURL).isEmpty)
        _ = context
    }

    // MARK: Schneller erfassen (S-071 bis S-073)

    private static func capture(_ model: AppModel, _ canvas: BoardCanvasView) async {
        let home = model.addBoard(rename: false)
        model.rename(home.uid, to: "Erfassen-Test")
        model.selectedBoard = home.uid
        guard await waitFor({ canvas.board?.uid == home.uid }) else { return check("Erfassen-Test: Fläche bereit", false) }
        func inbox() -> [Card] { home.cards.filter { !$0.isDeleted && $0.inInbox }.sorted { $0.order < $1.order } }

        // S-071 Schnell-Notiz
        check("S-071 Testläufe melden kein globales Kürzel an", !QuickNote.shared.registered && !QuickNote.enabled)
        QuickNote.shared.model = model
        QuickNote.shared.show()
        check("S-071 das Fenster erscheint über allem", QuickNote.shared.panel?.isVisible == true && QuickNote.shared.panel?.level == .floating)
        QuickNote.shared.save("Idee für morgen")
        check("S-071 die Notiz liegt in „Unsortiert“ des gezeigten Boards, das Fenster ist zu",
              inbox().last?.text == "Idee für morgen" && QuickNote.shared.panel?.isVisible != true)
        QuickNote.shared.toggle()
        QuickNote.shared.toggle()
        check("S-071 das Kürzel öffnet und schließt", QuickNote.shared.panel?.isVisible != true)
        model.addToInbox(text: "https://example.com/seite")
        check("S-071 eine Adresse wird eine Linkkarte", inbox().last?.kind == .link && inbox().last?.linkURL == "https://example.com/seite")
        check("S-071 leere Notiz wird nicht abgelegt", model.addToInbox(text: "   ") == nil)

        // S-072 Teilen-Menü: was die Erweiterung ablegt, holt die App ab.
        let share = NSPasteboard(name: ShareInbox.pasteboardName)
        share.clearContents()
        let link = NSPasteboardItem()
        link.setString("https://example.org/artikel", forType: .URL)
        link.setString("Ein Artikel", forType: NSPasteboard.PasteboardType("public.url-name"))
        let note = NSPasteboardItem()
        note.setString("Markierter Text aus Safari", forType: .string)
        let picture = NSPasteboardItem()
        if let tiff = NSImage(size: NSSize(width: 40, height: 20), flipped: false, drawingHandler: { r in
            NSColor.systemOrange.setFill(); r.fill(); return true
        }).tiffRepresentation { picture.setData(tiff, forType: .tiff) }
        share.writeObjects([link, note, picture])
        let before = inbox().count
        ShareInbox.handle(URL(string: "pinnwerk://share")!, model: model)
        let added = inbox().suffix(3)
        check("S-072 geteilter Link, Text und Bild landen in „Unsortiert“", inbox().count == before + 3
              && added.map(\.kind) == [.link, .text, .image] && added.first?.linkTitle == "Ein Artikel",
              "\(added.map(\.kindRaw))")
        check("S-072 das Bild wurde als eigene Datei übernommen", added.last.map { model.images.exists($0.imageFile) } == true)
        check("S-072 die Ablage ist danach leer", (share.pasteboardItems ?? []).isEmpty)
        ShareInbox.handle(URL(string: "pinnwerk://note?text=Aus%20einem%20Skript")!, model: model)
        check("S-072 pinnwerk://note legt eine Notiz ab", inbox().last?.text == "Aus einem Skript")
        share.releaseGlobally()

        // S-073 Kurzbefehle
        let add = AddNoteIntent()
        add.text = "Per Kurzbefehl"
        _ = try? await add.perform()
        check("S-073 „Notiz anlegen“ legt die Notiz in „Unsortiert“", inbox().last?.text == "Per Kurzbefehl")
        let other = model.addBoard(rename: false)
        model.rename(other.uid, to: "Ziel")
        let addTo = AddNoteIntent()
        addTo.text = "Ins Ziel"
        addTo.board = BoardEntity(id: other.uid, name: other.name)
        _ = try? await addTo.perform()
        check("S-073 mit Board: landet dort", other.cards.contains { $0.inInbox && $0.text == "Ins Ziel" })
        let open = OpenBoardIntent()
        open.board = BoardEntity(id: home.uid, name: home.name)
        _ = try? await open.perform()
        check("S-073 „Board öffnen“ zeigt das Board", model.selectedBoard == home.uid)
        let suggested = (try? await BoardQuery().suggestedEntities()) ?? []
        check("S-073 Kurzbefehle bieten alle Boards an", Set(suggested.map(\.id)) == Set(model.topBoards().map(\.uid)))
        let found = (try? await BoardQuery().entities(matching: "erfassen")) ?? []
        check("S-073 Suche nach Namen", found.map(\.id) == [home.uid])
        let empty = AddNoteIntent()
        empty.text = "  "
        let failed: Bool
        do { _ = try await empty.perform(); failed = false } catch { failed = true }
        check("S-073 leere Notiz meldet einen Fehler", failed)
    }

    // MARK: Hilfen

    private static func waitFor(_ condition: () -> Bool, seconds: Double = 3) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition() {
            if Date.now > end { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    private static func mouse(_ type: NSEvent.EventType, _ view: NSView, _ p: CGPoint, clicks: Int = 1,
                              flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
                           windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                           clickCount: clicks, pressure: 1)
    }

    private static func click(_ view: NSView, at p: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
        if let e = mouse(.leftMouseDown, view, p, clicks: clicks, flags: flags) { view.mouseDown(with: e) }
        if let e = mouse(.leftMouseUp, view, p, clicks: clicks, flags: flags) { view.mouseUp(with: e) }
    }

    private static func drag(_ view: NSView, from p: CGPoint, by d: CGSize, flags: NSEvent.ModifierFlags = []) {
        let end = CGPoint(x: p.x + d.width, y: p.y + d.height)
        if let e = mouse(.leftMouseDown, view, p, flags: flags) { view.mouseDown(with: e) }
        for i in 1...5 {
            let t = CGFloat(i) / 5
            if let e = mouse(.leftMouseDragged, view, CGPoint(x: p.x + d.width * t, y: p.y + d.height * t), flags: flags) {
                view.mouseDragged(with: e)
            }
        }
        if let e = mouse(.leftMouseUp, view, end, flags: flags) { view.mouseUp(with: e) }
    }

    /// Zieht von einem Flächenpunkt zu einem anderen.
    private static func drag(_ canvas: BoardCanvasView, canvasFrom a: CGPoint, to b: CGPoint, flags: NSEvent.ModifierFlags = []) {
        let pa = canvas.viewPoint(ofCanvas: a), pb = canvas.viewPoint(ofCanvas: b)
        drag(canvas, from: pa, by: CGSize(width: pb.x - pa.x, height: pb.y - pa.y), flags: flags)
    }

    private static func key(_ view: NSView, code: UInt16, flags: NSEvent.ModifierFlags = []) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                       windowNumber: view.window?.windowNumber ?? 0, context: nil,
                                       characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                                       keyCode: code) else { return }
        view.keyDown(with: e)
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Beendet über NSApp.terminate, nie exit(), und schließt vorher Sheets.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
