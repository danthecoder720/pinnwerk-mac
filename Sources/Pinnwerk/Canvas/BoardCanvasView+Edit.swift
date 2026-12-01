import AppKit
import PinnwerkKit

/// Widerrufen, Kopieren, Duplizieren, Alles auswählen und Tastaturauswahl (S-021 bis S-026).
///
/// Jeder Schritt merkt sich, wie die betroffenen Karten vorher und nachher aussahen
/// (CardSnapshot). Widerrufen stellt den Vorher-Zustand her, Wiederholen den Nachher-Zustand.
/// Die Schritte liegen im UndoManager des Fensters; das Menü „Bearbeiten“ nennt sie.
extension BoardCanvasView {
    static let cardsType = NSPasteboard.PasteboardType(CardClipboard.typeIdentifier)

    // MARK: Schritte zum Widerrufen

    /// Die Karten, wie sie jetzt sind. Fehlt eine, steht nil da.
    func snapshot(_ ids: some Sequence<UUID>) -> [UUID: CardSnapshot?] {
        var result: [UUID: CardSnapshot?] = [:]
        // .some(...) statt einer Zuweisung von nil: die würde den Eintrag löschen statt „fehlt“ zu sagen.
        for id in ids { result[id] = .some((cards[id] ?? arrows[id]).map(CardSnapshot.init)) }
        return result
    }

    /// Zustand „diese Karten gibt es nicht“.
    func absent(_ ids: some Sequence<UUID>) -> [UUID: CardSnapshot?] {
        var result: [UUID: CardSnapshot?] = [:]
        for id in ids { result[id] = .some(nil) }
        return result
    }

    /// Trägt einen Schritt ein. Schritte ohne Änderung werden übergangen.
    func registerStep(_ name: String, before: [UUID: CardSnapshot?], after: [UUID: CardSnapshot?]) {
        let step = CardStep(name: name, before: before, after: after)
        guard !step.isEmpty, let undoManager else { return }
        // Von sich aus fasst der UndoManager alles bis zum Ende eines Ereignisses zu einer Gruppe
        // zusammen. Schritte nach einem Import im Hintergrund (Bilder, Einsetzen, Duplizieren)
        // gehören zu keinem Ereignis; ihre Gruppe bliebe offen, und der nächste Schritt landete
        // mit darin. Darum bekommt ein Schritt ohne offene Gruppe seine eigene, geschlossene.
        let own = undoManager.groupingLevel == 0 && undoManager.groupsByEvent
            && !undoManager.isUndoing && !undoManager.isRedoing
        if own {
            undoManager.groupsByEvent = false
            undoManager.beginUndoGrouping()
        }
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.restore(step.before, inverse: step.after, name: step.name) }
        }
        undoManager.setActionName(name)
        if own {
            undoManager.endUndoGrouping()
            undoManager.groupsByEvent = true
        }
    }

    /// Führt eine Änderung an Karten aus und trägt sie als einen Schritt ein.
    func perform(_ name: String, on ids: Set<UUID>, _ change: () -> Void) {
        guard !ids.isEmpty else { return }
        let before = snapshot(ids)
        change()
        registerStep(name, before: before, after: snapshot(ids))
    }

    /// Neu angelegte Karten als ein Schritt („Bild hinzufügen“, „Einsetzen“ …).
    func registerCreated(_ ids: [UUID], name: String) {
        registerStep(name, before: absent(ids), after: snapshot(ids))
    }

    /// Widerrufen oder Wiederholen: stellt `state` her und trägt den umgekehrten Schritt ein.
    /// Liegen die Karten auf einem anderen Board, wechselt die Fläche dorthin; liegen sie
    /// außerhalb des Ausschnitts, springt der Ausschnitt zu ihnen.
    func restore(_ state: [UUID: CardSnapshot?], inverse: [UUID: CardSnapshot?], name: String) {
        guard let context = model?.container.mainContext else { return }
        let undoing = undoManager?.isUndoing == true
        if editingID != nil { endEditing() }
        let boards = CardHistory.apply(state, in: context)
        // Betrifft der Schritt das gezeigte Board, bleibt es; sonst wechselt die Fläche dorthin.
        if let current = board?.uid, boards.contains(current) {
            reloadCards()
        } else if let target = boards.first, let other = model?.board(target) {
            model?.selectedBoard = target
            show(other)
        } else {
            reloadCards()
        }
        let present = state.compactMap { $0.value != nil ? $0.key : nil }
        selection = Set(present).intersection(cards.keys)
        reveal(selection)
        registerStep(name, before: inverse, after: state)
        model?.scheduleSave()
        announce(undoing ? "„\(name)“ widerrufen" : "„\(name)“ wiederholt")
    }

    /// Holt Karten in den sichtbaren Bereich, wenn keine davon zu sehen ist.
    func reveal(_ ids: Set<UUID>) {
        let rects = ids.compactMap { cards[$0].map(rect(of:)) }
        guard let first = rects.first, bounds.width > 0 else { return }
        let union = rects.dropFirst().reduce(first) { $0.union($1) }
        if viewport.visibleCanvasRect(viewSize: bounds.size).intersects(union) { return }
        setViewport(Viewport(centerX: union.midX, centerY: union.midY, zoom: viewport.zoom), animated: true)
    }

    // MARK: Auswahl (S-021, S-026)

    override func selectAll(_ sender: Any?) {
        selection = Set(cards.keys)
        if selection.count > 1 { announce("\(selection.count) Karten ausgewählt") }
    }

    /// ⌥-Pfeiltasten: nächste Karte in dieser Richtung, ohne Auswahl die erste in Leserichtung.
    func selectNearest(_ direction: CardGeometry.Direction) {
        let items = self.items
        let next: UUID?
        if let current = selection.count == 1 ? selection.first : nil {
            next = CardGeometry.nearest(from: current, direction, in: items)
        } else {
            next = CardGeometry.readingOrder(items).first
        }
        guard let next, let card = cards[next] else { return }
        selection = [next]
        reveal([next])
        if let element = (accessibilityChildren() as? [NSAccessibilityElement])?.first(where: {
            $0.accessibilityLabel() == accessibilityLabelText(of: card) }) {
            NSAccessibility.post(element: element, notification: .focusedUIElementChanged)
        }
        announce(accessibilityLabelText(of: card))
    }

    // MARK: Kopieren, Ausschneiden, Einsetzen (S-023)

    @objc func copy(_ sender: Any?) {
        writeSelection(to: .general)
    }

    @objc func cut(_ sender: Any?) {
        guard writeSelection(to: .general) else { return }
        deleteSelection(actionName: "Ausschneiden")
    }

    /// Schreibt die Auswahl in die Zwischenablage: vollständig für Pinnwerk, als reiner Text für andere Apps.
    @discardableResult
    func writeSelection(to pasteboard: NSPasteboard) -> Bool {
        let snapshots = withArrows(expanded(selection)).compactMap { (cards[$0] ?? arrows[$0]).map(CardSnapshot.init) }
        guard !snapshots.isEmpty, let store = model?.images else { return false }
        var paths: [String: String] = [:]
        for card in snapshots where card.kind == .image && store.exists(card.imageFile) {
            paths[card.imageFile] = store.fileURL(card.imageFile).path
        }
        guard let data = CardClipboard.encode(.init(cards: snapshots, imagePaths: paths)) else { return false }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.cardsType)
        let text = CardClipboard.plainText(snapshots)
        if !text.isEmpty { pasteboard.setString(text, forType: .string) }
        return true
    }

    /// Setzt Pinnwerk-Karten ein: neue IDs, eigene Bildkopien, mittig um `point`.
    @discardableResult
    func insertCards(_ payload: CardClipboard.Payload, at point: CGPoint, name: String) async -> [UUID] {
        guard let board, let store = model?.images else { return [] }
        let placed = CardClipboard.placed(payload.cards, centeredAt: point, boardUID: board.uid,
                                          frontZ: CardGeometry.frontZ(items))
        let ids = await insertSnapshots(placed, images: store, paths: payload.imagePaths)
        if !ids.isEmpty { registerCreated(ids, name: name) }
        return ids
    }

    /// Neue Karten aus Vorlagen anlegen: eigene Bildkopien, Spalten ordnen sich, Auswahl.
    /// `paths` nennt die Bilddateien; ohne Angabe die Dateien im eigenen Bilder-Ordner.
    func insertSnapshots(_ snapshots: [CardSnapshot], images store: ImageStore, paths: [String: String]? = nil) async -> [UUID] {
        guard let board, let context = board.modelContext else { return [] }
        let boardID = board.uid
        var files = paths ?? [:]
        if paths == nil {
            for card in snapshots where card.kind == .image && store.exists(card.imageFile) {
                files[card.imageFile] = store.fileURL(card.imageFile).path
            }
        }
        let placed = await copyImages(snapshots, paths: files, store: store)
        guard self.board?.uid == boardID else { return [] }
        var state: [UUID: CardSnapshot?] = [:]
        for card in placed { state[card.uid] = card }
        CardHistory.apply(state, in: context)
        reloadCards()
        relayoutColumns(placed.filter { $0.kind == .column }.map(\.uid))
        let ids = placed.map(\.uid)
        selection = Set(ids)
        updateAccessibility()
        model?.scheduleSave()
        return ids
    }

    /// Jede eingesetzte oder duplizierte Bildkarte bekommt ihre eigene Bilddatei.
    private func copyImages(_ cards: [CardSnapshot], paths: [String: String], store: ImageStore) async -> [CardSnapshot] {
        await Task.detached(priority: .userInitiated) {
            cards.map { card in
                guard card.kind == .image, let path = paths[card.imageFile],
                      let name = try? store.duplicate(URL(fileURLWithPath: path)) else { return card }
                var copy = card
                copy.imageFile = name
                return copy
            }
        }.value
    }

    // MARK: Duplizieren (S-024)

    @objc func duplicate(_ sender: Any?) {
        Task { _ = await duplicateSelection() }
    }

    @discardableResult
    func duplicateSelection() async -> [UUID] {
        guard editingID == nil, let board, let store = model?.images else { return [] }
        let originals = withArrows(expanded(selection)).compactMap { (cards[$0] ?? arrows[$0]).map(CardSnapshot.init) }
        guard !originals.isEmpty else { return [] }
        let copies = CardClipboard.duplicated(originals, boardUID: board.uid, frontZ: CardGeometry.frontZ(items))
        let ids = await insertSnapshots(copies, images: store)
        if !ids.isEmpty { registerCreated(ids, name: "Duplizieren") }
        return ids
    }
}
