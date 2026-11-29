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

    // MARK: Neustart (S-013)

    private static func persistWrite(_ model: AppModel) async {
        let board = model.addBoard(rename: false)
        model.rename(board.uid, to: "Neustart-Test")
        guard await waitFor({ model.canvas?.board?.uid == board.uid }), let canvas = model.canvas else {
            check("Fläche zeigt das Board", false)
            return
        }
        canvas.createTextCard(at: CGPoint(x: 0, y: 0))
        (canvas.window?.firstResponder as? NSTextView)?.insertText(persistText, replacementRange: NSRange(location: 0, length: 0))
        // Sofort beenden, noch im Modus Bearbeiten und bevor das verzögerte Speichern läuft.
        check("S-013 Text getippt, Beenden noch während der Bearbeitung", canvas.editingID != nil)
    }

    private static func persistRead(_ model: AppModel) {
        let board = model.boards().first { $0.name == "Neustart-Test" }
        check("S-013 nach Neustart ist das Board da", board != nil)
        check("S-013 nach Neustart ist der Text vollständig da", board?.cards.first?.text == persistText,
              board?.cards.first?.text ?? "keine Karte")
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

    private static func mouse(_ type: NSEvent.EventType, _ view: NSView, _ p: CGPoint, clicks: Int = 1) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                           windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                           clickCount: clicks, pressure: 1)
    }

    private static func click(_ view: NSView, at p: CGPoint, clicks: Int = 1) {
        if let e = mouse(.leftMouseDown, view, p, clicks: clicks) { view.mouseDown(with: e) }
        if let e = mouse(.leftMouseUp, view, p, clicks: clicks) { view.mouseUp(with: e) }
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
