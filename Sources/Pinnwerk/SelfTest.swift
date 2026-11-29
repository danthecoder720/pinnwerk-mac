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
        _ = await waitFor { model.canvas?.board?.uid == first.uid }
        check("S-014 die Fläche im Fenster zeigt alle sichtbaren Texte", canvas.visibleCardsWithoutText == 0)

        // S-008 Doppelklick auf freie Fläche
        click(canvas, at: canvas.viewPoint(ofCanvas: CGPoint(x: 100, y: 100)), clicks: 2)
        let card = first.cards.first
        check("S-008 Doppelklick legt eine Textkarte an", first.cards.count == 1)
        check("S-008 die Karte liegt an der Klickstelle",
              card.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) } == CardGeometry.newTextCardRect(at: CGPoint(x: 100, y: 100)))
        check("S-008 man kann sofort tippen", canvas.editingID == card?.uid && canvas.window?.firstResponder is NSTextView)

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

    private static func drag(_ view: NSView, from p: CGPoint, by d: CGSize) {
        let end = CGPoint(x: p.x + d.width, y: p.y + d.height)
        if let e = mouse(.leftMouseDown, view, p) { view.mouseDown(with: e) }
        for i in 1...5 {
            let t = CGFloat(i) / 5
            if let e = mouse(.leftMouseDragged, view, CGPoint(x: p.x + d.width * t, y: p.y + d.height * t)) {
                view.mouseDragged(with: e)
            }
        }
        if let e = mouse(.leftMouseUp, view, end) { view.mouseUp(with: e) }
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
