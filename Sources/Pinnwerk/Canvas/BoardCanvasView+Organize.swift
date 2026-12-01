import AppKit
import SwiftData
import PinnwerkKit

/// Ordnen auf der Fläche (Phase 9, S-031 bis S-038): Werkzeuge, Unterboards, Verknüpfungen,
/// Karten in andere Boards, Spalten, Fach „Unsortiert“, Reihenfolge, Fixieren, ⌥-Ziehen.
///
/// Schritte, die mehrere Karten auf einmal verändern (Spalten ordnen sich neu, Karten wandern
/// in ein anderes Board), merken sich alle Karten des Boards vorher (`trackAll`) und tragen
/// nur die geänderten als Schritt ein (`registerDiff`).
extension BoardCanvasView {
    /// Wohin gezogene Karten fallen, wenn man jetzt loslässt.
    enum DropTarget: Equatable {
        /// Auf eine Board-Karte oder Verknüpfung: Die Karten wandern in dieses Board (S-034).
        case board(card: UUID)
        /// In eine Spalte an Stelle `index` (S-035).
        case column(UUID, index: Int)
        /// Ins Fach „Unsortiert“ (S-036).
        case inbox
    }

    /// Die Werkzeuge der Werkzeugleiste links (S-031).
    enum Tool: String, CaseIterable, Identifiable {
        case text, note, tasks, shape, sticker, arrow, pen, board, column, link, image, audio, swatch
        var id: String { rawValue }
        var title: String {
            switch self {
            case .text: "Text"
            case .note: "Notiz"
            case .arrow: "Pfeil"
            case .pen: "Stift"
            case .board: "Board"
            case .column: "Spalte"
            case .link: "Link"
            case .image: "Bild"
            case .audio: "Audio"
            case .tasks: "Aufgaben"
            case .swatch: "Farbe"
            case .shape: "Form"
            case .sticker: "Sticker"
            }
        }
        var symbol: String {
            switch self {
            case .text: "text.alignleft"
            case .note: "note.text"
            case .arrow: "arrow.up.right"
            case .pen: "scribble.variable"
            case .board: "square.on.square"
            case .column: "rectangle.split.1x2"
            case .link: "link"
            case .image: "photo"
            case .audio: "music.note"
            case .tasks: "checklist"
            case .swatch: "paintpalette"
            case .shape: "circle.square"
            case .sticker: "face.smiling"
            }
        }
        var help: String {
            switch self {
            case .text: "Eine Textkarte anlegen (⇧⌘N). Zum Ablegen auf die Fläche ziehen."
            case .note: "Einen farbigen Notizzettel anlegen (⇧⌘M). Rechtsklick wählt die Farbe."
            case .arrow: "Pfeile zwischen Karten ziehen (⇧⌘A). Esc beendet."
            case .pen: "Auf der Fläche zeichnen (⇧⌘D). Esc beendet."
            case .board: "Ein Board in diesem Board anlegen (⌥⌘N). Zum Ablegen auf die Fläche ziehen."
            case .column: "Eine Spalte anlegen, die Karten untereinander ordnet (⇧⌘K). Zum Ablegen auf die Fläche ziehen."
            case .link: "Einen Link auf das Board legen (⇧⌘L). Zum Ablegen auf die Fläche ziehen."
            case .image: "Ein Bild auf das Board holen (⇧⌘B). Zum Ablegen auf die Fläche ziehen."
            case .audio: "Ein Lied oder eine Audiodatei auf das Board holen (⇧⌘T). Zum Ablegen auf die Fläche ziehen."
            case .tasks: "Eine Aufgabenliste anlegen, eine Aufgabe pro Zeile (⇧⌘C). Zum Ablegen auf die Fläche ziehen."
            case .swatch: "Eine Farbe als Karte ablegen, mit HEX, RGB oder HSL (⇧⌘R). Zum Ablegen auf die Fläche ziehen."
            case .shape: "Einen Kreis, ein Rechteck, eine Wolke oder eine Sprechblase mit Text anlegen. Rechtsklick wählt die Form."
            case .sticker: "Ein Emoji als Sticker auf das Board legen. Zum Ablegen auf die Fläche ziehen."
            }
        }
        /// Farbe des Symbols in der Werkzeugleiste (Phase 10). Text bleibt neutral.
        var color: CardColor? {
            switch self {
            case .text: nil
            case .note: .sand
            case .arrow: .coral
            case .pen: nil
            case .board: .lavender
            case .column: .sage
            case .link: .sky
            case .image: .rose
            case .audio: .coral
            case .tasks: .sage
            case .swatch: .lavender
            case .shape: .sky
            case .sticker: .sand
            }
        }
        /// Kennung beim Ziehen aus der Werkzeugleiste.
        var dragString: String { Self.dragPrefix + rawValue }
        static let dragPrefix = "pinnwerk-werkzeug:"
    }

    static let inboxDragPrefix = "pinnwerk-unsortiert:"

    // MARK: Schritte über mehrere Karten

    /// Alle Karten des Boards, auch die im Fach „Unsortiert“.
    var liveBoardCards: [Card] {
        board?.cards.filter { !$0.isDeleted && $0.modelContext != nil } ?? []
    }

    func trackAll() -> [UUID: CardSnapshot?] {
        var result: [UUID: CardSnapshot?] = [:]
        for card in liveBoardCards { result[card.uid] = CardSnapshot(card) }
        return result
    }

    /// Trägt alle Karten als Schritt ein, die sich seit `before` geändert haben, auch neue,
    /// gelöschte und in ein anderes Board gewanderte.
    func registerDiff(_ name: String, before: [UUID: CardSnapshot?]) {
        guard let context = model?.container.mainContext else { return }
        var after: [UUID: CardSnapshot?] = [:]
        for card in liveBoardCards { after[card.uid] = CardSnapshot(card) }
        for id in before.keys where after[id] == nil {
            let card = CardHistory.card(id, in: context)
            after[id] = card.flatMap { $0.isDeleted ? nil : CardSnapshot($0) }
        }
        var b: [UUID: CardSnapshot?] = [:], a: [UUID: CardSnapshot?] = [:]
        for id in Set(before.keys).union(after.keys) {
            let old = before[id] ?? .some(nil), new = after[id] ?? .some(nil)
            if old != new {
                b[id] = old
                a[id] = new
            }
        }
        registerStep(name, before: b, after: a)
    }

    // MARK: Auswahl erweitern

    /// Karten, die zu einer Spalte gehören.
    func members(of column: UUID) -> [Card] {
        cards.values.filter { $0.columnUID == column }.sorted { ($0.order, $0.y) < ($1.order, $1.y) }
    }

    /// Eine ausgewählte Spalte nimmt ihre Karten mit (Bewegen, Kopieren, Löschen, Reihenfolge).
    func expanded(_ ids: Set<UUID>) -> Set<UUID> {
        var result = ids
        for id in ids where cards[id]?.kind == .column {
            result.formUnion(members(of: id).map(\.uid))
        }
        return result
    }

    /// Was beim Ziehen mitgeht: fixierte Karten bleiben liegen (S-037).
    /// Ein Rahmen nimmt die Karten mit, die ganz in ihm liegen (S-065).
    func dragIDs(for ids: Set<UUID>) -> [UUID] {
        var all = expanded(ids)
        for id in ids where cards[id]?.kind == .frame && cards[id]?.locked == false {
            all.formUnion(expanded(Set(frameMembers(of: id))))
        }
        return all.filter { cards[$0]?.locked == false }
    }

    func canResize(_ card: Card) -> Bool {
        !card.locked && !isInColumn(card)
    }

    func isInColumn(_ card: Card) -> Bool {
        guard let column = card.columnUID else { return false }
        return cards[column]?.kind == .column
    }

    // MARK: Spalten (S-035)

    /// Ordnet die Karten einer Spalte untereinander an und passt die Höhe der Spalte an.
    func relayoutColumn(_ id: UUID) {
        guard let column = cards[id], column.kind == .column else { return }
        let list = members(of: id)
        let width = ColumnLayout.memberWidth(columnWidth: column.width)
        let result = ColumnLayout.layout(column: rect(of: column), members: list.map { card in
            switch card.kind {
            case .image:
                return .init(id: card.uid, height: card.height, aspect: card.height / max(card.width, 1))
            case .text:
                // Textkarten in einer Spalte wachsen mit ihrem Text.
                let needed = CardEditor.height(for: card.text, width: width) + 2 * CardLayer.textInset.height
                return .init(id: card.uid, height: needed)
            default:
                return .init(id: card.uid, height: card.height)
            }
        })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var z = column.zIndex
        for (index, card) in list.enumerated() {
            if card.order != index { card.order = index }
            if let r = result.rects[card.uid], r != rect(of: card) {
                card.x = r.minX
                card.y = r.minY
                card.width = r.width
                card.height = r.height
            }
            // Karten liegen immer über ihrer Spalte.
            if card.zIndex <= z { card.zIndex = max(z + 1, CardGeometry.frontZ(items)) }
            z = card.zIndex
            refreshLayer(card)
        }
        if column.height != result.height { column.height = result.height }
        refreshLayer(column)
        CATransaction.commit()
        model?.scheduleSave()
    }

    func relayoutColumns(_ ids: some Sequence<UUID>) {
        for id in Set(ids) { relayoutColumn(id) }
    }

    /// Spalten, in denen eine der Karten steckt.
    func columns(of ids: some Sequence<UUID>) -> Set<UUID> {
        Set(ids.compactMap { id in cards[id].flatMap { isInColumn($0) ? $0.columnUID : nil } })
    }

    /// Setzt Karten an Stelle `index` in eine Spalte (Reihenfolge von oben nach unten).
    func insert(_ ids: [UUID], into column: UUID, at index: Int) {
        let moving = ids.compactMap { cards[$0] }.filter { $0.kind != .column }
            .sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let old = columns(of: moving.map(\.uid)).subtracting([column])
        var list = members(of: column).filter { card in !moving.contains { $0.uid == card.uid } }
        list.insert(contentsOf: moving, at: min(max(index, 0), list.count))
        for (i, card) in list.enumerated() {
            card.columnUID = column
            card.order = i
        }
        relayoutColumn(column)
        relayoutColumns(old)
    }

    /// Nimmt Karten aus ihren Spalten; sie liegen dann frei, wo sie gerade sind.
    func release(_ ids: some Sequence<UUID>) {
        let old = columns(of: ids)
        for id in ids {
            guard let card = cards[id], isInColumn(card), let column = card.columnUID, !Set(ids).contains(column) else { continue }
            card.columnUID = nil
            refreshLayer(card)
        }
        relayoutColumns(old)
    }

    /// Werkzeug „Spalte“: Titel gleich zum Tippen.
    @discardableResult
    func createColumn(at point: CGPoint? = nil) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        let width = ColumnLayout.defaultWidth
        let center = point ?? visibleCenter
        let card = Card(kind: .column, x: center.x - width / 2, y: center.y - 60, width: width,
                        height: ColumnLayout.layout(column: .zero, members: []).height)
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        selection = [card.uid]
        model?.scheduleSave()
        editBeforeForNew([card.uid])
        beginEditing(card.uid)
        updateAccessibility()
        return card
    }

    // MARK: Unterboards und Verknüpfungen (S-032, S-033)

    /// Werkzeug „Board“: legt ein Unterboard und seine Karte an, Name gleich zum Tippen.
    @discardableResult
    func createBoardCard(at center: CGPoint? = nil, edit: Bool = true) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        let child = Board(name: "Neues Board", sortIndex: 0)
        child.isNested = true
        context.insert(child)
        let size = CardGeometry.boardCardSize
        let c = center ?? visibleCenter
        let card = Card(kind: .board, x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
        card.refBoard = child.uid
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        selection = [card.uid]
        model?.saveNow()
        updateAccessibility()
        if edit {
            editBeforeForNew([card.uid])
            beginEditing(card.uid)
        } else {
            registerCreated([card.uid], name: "Neues Board")
        }
        return card
    }

    /// Verknüpfung zu `boardID`, neben `near` oder in der Mitte.
    @discardableResult
    func createShortcut(to boardID: UUID, near: UUID? = nil) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        let size = CardGeometry.shortcutCardSize
        var origin = CGPoint(x: visibleCenter.x - size.width / 2, y: visibleCenter.y - size.height / 2)
        if let near, let other = cards[near] { origin = CGPoint(x: other.x + other.width + 24, y: other.y) }
        let card = Card(kind: .shortcut, x: origin.x, y: origin.y, width: size.width, height: size.height)
        card.refBoard = boardID
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        selection = [card.uid]
        model?.scheduleSave()
        updateAccessibility()
        registerCreated([card.uid], name: "Verknüpfung erstellen")
        announce("Verknüpfung erstellt")
        return card
    }

    /// Das Board, auf das eine Board-Karte oder Verknüpfung zeigt; nil, wenn es gelöscht ist.
    func target(of card: Card) -> Board? {
        guard card.kind == .board || card.kind == .shortcut, let id = card.refBoard,
              let context = model?.container.mainContext, let target = CardHistory.board(id, in: context),
              !target.isDeleted else { return nil }
        // Ein Unterboard ohne Board-Karte ist gelöscht (nur noch bis zum Neustart da, für ⌘Z).
        if target.isNested && BoardTree.parent(of: target, in: context) == nil { return nil }
        return target
    }

    /// Doppelklick oder ⌘↓: Board öffnen.
    func openBoard(_ id: UUID) {
        guard let card = cards[id] else { return }
        guard let target = target(of: card) else {
            model?.showNotice("Dieses Board gibt es nicht mehr.")
            return
        }
        model?.open(target.uid)
    }

    /// Doppelklick auf eine Karte: Boards öffnen, sonst bearbeiten.
    func openOrEdit(_ id: UUID) {
        guard let card = cards[id] else { return }
        switch card.kind {
        case .board, .shortcut: openBoard(id)
        case .stroke: break
        case _ where card.isPlayable: toggleMedia(id)
        default: beginEditing(id)
        }
    }

    // MARK: Karten in ein anderes Board (S-034)

    /// Verschiebt Karten nach `target`. Sie liegen dort mittig im zuletzt gesehenen Ausschnitt.
    @discardableResult
    func move(_ ids: some Sequence<UUID>, to target: Board) -> Bool {
        guard let board, target.uid != board.uid, let context = model?.container.mainContext else { return false }
        let moving = expanded(Set(ids)).compactMap { cards[$0] }.filter { card in
            // Ein Board kann nicht in sich selbst oder in eines seiner Unterboards wandern.
            guard card.kind == .board, let sub = card.refBoard.flatMap({ CardHistory.board($0, in: context) }) else { return true }
            return !BoardTree.contains(sub, target, in: context)
        }
        guard !moving.isEmpty else {
            model?.showNotice("Ein Board kann nicht in sich selbst liegen.")
            return false
        }
        let movingIDs = Set(moving.map(\.uid))
        let old = columns(of: movingIDs)
        let rects = moving.map(rect(of:))
        let union = rects.dropFirst().reduce(rects[0]) { $0.union($1) }
        let dx = target.viewportX - union.midX, dy = target.viewportY - union.midY
        var z = (target.cards.filter { !$0.isDeleted }.map(\.zIndex).max() ?? -1) + 1
        for card in moving.sorted(by: { $0.zIndex < $1.zIndex }) {
            card.x += dx
            card.y += dy
            card.zIndex = z
            z += 1
            card.inInbox = false
            if let column = card.columnUID, !movingIDs.contains(column) { card.columnUID = nil }
            card.board = target
            card.modifiedAt = .now
            removeCardLayer(card.uid)
        }
        // Pfeile zwischen mitwandernden Karten wandern mit (S-041).
        for arrow in arrows.values where arrow.fromCard.map(movingIDs.contains) == true && arrow.toCard.map(movingIDs.contains) == true {
            arrow.board = target
            removeArrowLayer(arrow.uid)
        }
        relayoutColumns(old)
        model?.scheduleSave()
        updateAccessibility()
        let n = moving.count
        announce(n == 1 ? "Karte in „\(target.name)“ gelegt" : "\(n) Karten in „\(target.name)“ gelegt")
        model?.showNotice(n == 1 ? "1 Karte in „\(target.name)“ gelegt" : "\(n) Karten in „\(target.name)“ gelegt")
        return true
    }

    /// Kontextmenü „In Board legen“.
    func moveSelection(to targetID: UUID) {
        guard let context = model?.container.mainContext, let target = CardHistory.board(targetID, in: context) else { return }
        let before = trackAll()
        if move(selection, to: target) { registerDiff("In Board legen", before: before) }
    }

    // MARK: Fach „Unsortiert“ (S-036)

    /// Karten im Fach, in ihrer Reihenfolge.
    var inboxCards: [Card] {
        liveBoardCards.filter(\.inInbox).sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    /// Legt Karten ins Fach. Spalten bleiben auf der Fläche.
    @discardableResult
    func moveToInbox(_ ids: some Sequence<UUID>) -> Int {
        let moving = ids.compactMap { cards[$0] }.filter { $0.kind != .column }
        guard !moving.isEmpty else { return 0 }
        let old = columns(of: moving.map(\.uid))
        var order = (inboxCards.map(\.order).max() ?? -1) + 1
        for card in moving.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            card.inInbox = true
            card.columnUID = nil
            card.order = order
            order += 1
            removeCardLayer(card.uid)
        }
        relayoutColumns(old)
        model?.scheduleSave()
        updateAccessibility()
        announce(moving.count == 1 ? "In „Unsortiert“ gelegt" : "\(moving.count) Karten in „Unsortiert“ gelegt")
        return moving.count
    }

    func moveSelectionToInbox() {
        let before = trackAll()
        if moveToInbox(selection) > 0 { registerDiff("In „Unsortiert“ legen", before: before) }
    }

    /// Holt eine Karte aus dem Fach auf die Fläche, mittig um `point`.
    @discardableResult
    func takeFromInbox(_ id: UUID, at point: CGPoint? = nil) -> Bool {
        guard let card = liveBoardCards.first(where: { $0.uid == id && $0.inInbox }) else { return false }
        let before = trackAll()
        let c = point ?? visibleCenter
        card.inInbox = false
        card.columnUID = nil
        card.x = c.x - card.width / 2
        card.y = c.y - card.height / 2
        card.zIndex = CardGeometry.frontZ(items)
        addLayer(for: card)
        selection = [id]
        model?.scheduleSave()
        updateAccessibility()
        registerDiff("Aus „Unsortiert“ holen", before: before)
        return true
    }

    func deleteFromInbox(_ id: UUID) {
        guard let card = liveBoardCards.first(where: { $0.uid == id && $0.inInbox }) else { return }
        let before = trackAll()
        if let context = card.modelContext {
            Trash.add(cards: [card], from: board, in: context)
            model?.trashVersion += 1
        }
        card.modelContext?.delete(card)
        model?.scheduleSave()
        registerDiff("Löschen", before: before)
    }

    // MARK: Ziehen: Ziele erkennen

    /// Ermittelt beim Ziehen, wohin die Karten fallen würden, und zeigt es an.
    func updateDropTarget(at p: CGPoint, viewPoint: CGPoint, moving ids: [UUID]) {
        let movingSet = Set(ids)
        var new: DropTarget?
        // Striche bleiben auf der Fläche: nicht ins Fach, nicht in Spalten (S-044).
        let strokes = ids.contains { cards[$0]?.kind == .stroke }
        if let model, model.inboxOpen, model.inboxFrame.contains(viewPoint), !strokes,
           ids.contains(where: { cards[$0]?.kind != .column }) {
            new = .inbox
        } else {
            let others = items.filter { !movingSet.contains($0.id) && cards[$0.id]?.kind != .stroke }
            if let hit = CardGeometry.topmost(at: p, in: others), let card = cards[hit] {
                switch card.kind {
                case .board, .shortcut:
                    if target(of: card) != nil { new = .board(card: hit) }
                case .column where !strokes && !ids.contains(where: { cards[$0]?.kind == .column }):
                    let rects = members(of: hit).filter { !movingSet.contains($0.uid) }.map(rect(of:))
                    new = .column(hit, index: ColumnLayout.insertionIndex(at: p.y, memberRects: rects))
                default:
                    // Über einer Karte in einer Spalte: zählt als Stelle in dieser Spalte.
                    if let column = card.columnUID, isInColumn(card), !strokes, !ids.contains(where: { cards[$0]?.kind == .column }) {
                        let rects = members(of: column).filter { !movingSet.contains($0.uid) }.map(rect(of:))
                        new = .column(column, index: ColumnLayout.insertionIndex(at: p.y, memberRects: rects))
                    }
                }
            }
        }
        setDropTarget(new, moving: movingSet)
    }

    func setDropTarget(_ new: DropTarget?, moving: Set<UUID> = []) {
        guard new != dropTarget else { return }
        let old = dropTarget
        dropTarget = new
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if case .board(let id) = old { layers[id]?.isDropTarget = false }
        if case .column(let id, _) = old { layers[id]?.isDropTarget = false }
        insertionLine.isHidden = true
        switch new {
        case .board(let id):
            layers[id]?.isDropTarget = true
        case .column(let id, let index):
            layers[id]?.isDropTarget = true
            if let column = cards[id] {
                let rects = members(of: id).filter { !moving.contains($0.uid) }.map(rect(of:))
                let y = ColumnLayout.insertionY(index: index, column: rect(of: column), memberRects: rects)
                let a = viewport.viewPoint(fromCanvas: CGPoint(x: column.x + ColumnLayout.padding, y: y), viewSize: bounds.size)
                let b = viewport.viewPoint(fromCanvas: CGPoint(x: column.x + column.width - ColumnLayout.padding, y: y), viewSize: bounds.size)
                effectiveAppearance.performAsCurrentDrawingAppearance {
                    insertionLine.strokeColor = NSColor.controlAccentColor.cgColor
                }
                insertionLine.frame = bounds
                let path = CGMutablePath()
                path.move(to: a)
                path.addLine(to: b)
                insertionLine.path = path
                insertionLine.isHidden = false
            }
        default:
            break
        }
        CATransaction.commit()
        model?.inboxHover = new == .inbox
    }

    /// Loslassen nach dem Ziehen: Ziel anwenden und als einen Schritt eintragen.
    func finishMove(ids: [UUID], original: [UUID: CGRect], dx: Double, dy: Double,
                    before: [UUID: CardSnapshot?], copy: Bool) {
        let target = dropTarget
        setDropTarget(nil)
        if copy {
            // ⌥-Ziehen (S-038): Originale zurück an ihren Platz, Kopien an die Ablagestelle.
            for id in ids { if let card = cards[id] { refreshLayer(card) } }
            Task { _ = await duplicate(ids, dx: dx, dy: dy, before: before) }
            return
        }
        switch target {
        case .board(let cardID):
            if let card = cards[cardID], let board = self.target(of: card) {
                for id in ids { if let card = cards[id], let r = original[id] { setRect(of: card, to: r) } }
                if move(ids, to: board) {
                    registerDiff("In Board legen", before: before)
                    return
                }
            }
        case .inbox:
            for id in ids { if let card = cards[id], let r = original[id] { setRect(of: card, to: r) } }
            if moveToInbox(ids) > 0 {
                registerDiff("In „Unsortiert“ legen", before: before)
                return
            }
        case .column(let column, let index):
            for id in ids { if let card = cards[id], let r = original[id] { setRect(of: card, to: r.offsetBy(dx: dx, dy: dy)) } }
            insert(ids, into: column, at: index)
            registerDiff("In Spalte legen", before: before)
            announce("In Spalte gelegt")
            return
        case nil:
            break
        }
        for id in ids {
            guard let r = original[id], let card = cards[id] else { continue }
            setRect(of: card, to: r.offsetBy(dx: dx, dy: dy))
        }
        // Spalten ordnen ihre Karten neu; herausgezogene Karten liegen frei.
        release(ids)
        relayoutColumns(ids.filter { cards[$0]?.kind == .column })
        registerDiff("Bewegen", before: before)
        announce("Bewegt")
    }

    /// Kopien mit Versatz (⌥-Ziehen).
    @discardableResult
    func duplicate(_ ids: [UUID], dx: Double, dy: Double, before: [UUID: CardSnapshot?]) async -> [UUID] {
        guard let board, let store = model?.images else { return [] }
        let originals = withArrows(Set(ids)).compactMap { (cards[$0] ?? arrows[$0]).map(CardSnapshot.init) }
        guard !originals.isEmpty else { return [] }
        let copies = CardClipboard.offsetCopies(originals, dx: dx, dy: dy, boardUID: board.uid, frontZ: CardGeometry.frontZ(items))
        let ids = await insertSnapshots(copies, images: store)
        registerDiff("Duplizieren", before: before)
        announce(ids.count == 1 ? "Kopie abgelegt" : "\(ids.count) Kopien abgelegt")
        return ids
    }

    // MARK: Reihenfolge und Fixieren (S-037)

    func arrange(_ action: ZOrder.Action) {
        let ids = expanded(selection)
        guard !ids.isEmpty else { return }
        let before = trackAll()
        let z = ZOrder.reordered(items, selected: ids, action)
        for (id, value) in z { if let card = cards[id], card.zIndex != value { card.zIndex = value; refreshLayer(card) } }
        relayoutColumns(cards.values.filter { $0.kind == .column }.map(\.uid))
        model?.scheduleSave()
        let name = switch action {
        case .forward: "Nach vorne holen"
        case .backward: "Nach hinten legen"
        case .front: "Ganz nach vorne"
        case .back: "Ganz nach hinten"
        }
        registerDiff(name, before: before)
        announce(name)
    }

    var selectionLocked: Bool {
        !selection.isEmpty && selection.allSatisfy { cards[$0]?.locked == true }
    }

    func toggleLock() {
        guard !selection.isEmpty else { return }
        let lock = !selectionLocked
        perform(lock ? "Position fixieren" : "Fixierung lösen", on: selection) {
            for id in selection {
                guard let card = cards[id] else { continue }
                card.locked = lock
                card.modifiedAt = .now
                refreshLayer(card)
            }
        }
        model?.scheduleSave()
        MenuState.shared.update(selectionLocked: selectionLocked)
        accessibilityCache = nil
        announce(lock ? "Position fixiert" : "Fixierung gelöst")
    }

    // MARK: Werkzeuge (S-031)

    /// Klick auf ein Werkzeug: Karte in der Mitte. Mit `point`: dort, wo es abgelegt wurde.
    func use(_ tool: Tool, at point: CGPoint? = nil) {
        guard board != nil else { return }
        if editingID != nil { endEditing() }
        window?.makeFirstResponder(self)
        switch tool {
        case .text:
            if let point { createTextCard(at: CGPoint(x: point.x - 90, y: point.y - 30)) } else { createTextCardInCenter() }
        case .note:
            createNote(at: point)
        case .arrow:
            setArrowMode(model?.arrowMode != true)
        case .pen:
            setDrawMode(model?.drawMode != true)
        case .board:
            createBoardCard(at: point)
        case .column:
            createColumn(at: point.map { CGPoint(x: $0.x, y: $0.y + 40) })
        case .link:
            if let point { model?.linkSheet = LinkSheetRequest(point: point) } else { model?.askForNewLink() }
        case .image:
            chooseImages(at: point)
        case .audio:
            chooseAudio(at: point)
        case .tasks:
            createTaskList(at: point)
        case .swatch:
            createSwatch(at: point)
        case .shape:
            createShape(model?.lastShape ?? .rectangle, at: point)
        case .sticker:
            createSticker(StickerSet.standard, at: point, choose: true)
        }
    }

    /// Ablegen aus der Werkzeugleiste oder aus dem Fach. true, wenn der Text dazu gehörte.
    func handleInternalDrop(_ text: String, at p: CGPoint) -> Bool {
        if text.hasPrefix(Tool.dragPrefix) {
            if let tool = Tool(rawValue: String(text.dropFirst(Tool.dragPrefix.count))) { use(tool, at: p) }
            return true
        }
        if text.hasPrefix(Self.inboxDragPrefix) {
            if let id = UUID(uuidString: String(text.dropFirst(Self.inboxDragPrefix.count))) { takeFromInbox(id, at: p) }
            return true
        }
        return false
    }

    // MARK: Kontextmenü

    /// „In Board legen“: alle Boards als Baum, ohne das aktuelle.
    func moveMenu() -> NSMenu {
        let menu = NSMenu()
        for (board, depth) in model?.boardOutline() ?? [] where board.uid != self.board?.uid {
            let item = menu.addItem(withTitle: board.name, action: #selector(moveToBoardMenu(_:)), keyEquivalent: "")
            item.representedObject = board.uid
            item.indentationLevel = min(depth, 8)
            item.target = self
        }
        if menu.items.isEmpty {
            menu.addItem(withTitle: "Keine anderen Boards", action: nil, keyEquivalent: "").isEnabled = false
        }
        return menu
    }

    @objc func moveToBoardMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { moveSelection(to: id) }
    }

    @objc func openBoardMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { openBoard(id) }
    }

    @objc func shortcutMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let card = cards[id], let target = target(of: card) else { return }
        createShortcut(to: target.uid, near: id)
    }

    @objc func inboxMenu(_ sender: Any?) { moveSelectionToInbox() }
    @objc func lockMenu(_ sender: Any?) { toggleLock() }
    @objc func forwardMenu(_ sender: Any?) { arrange(.forward) }
    @objc func backwardMenu(_ sender: Any?) { arrange(.backward) }
    @objc func frontMenu(_ sender: Any?) { arrange(.front) }
    @objc func backMenu(_ sender: Any?) { arrange(.back) }

    @objc func newToolHere(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any], let raw = pair.first as? String, let tool = Tool(rawValue: raw),
              let value = pair.last as? NSValue else { return }
        use(tool, at: value.pointValue)
    }

    /// Einträge für eine Karte: Reihenfolge, Fixieren, Unsortiert, Verschieben.
    func addOrganizeItems(to menu: NSMenu) {
        menu.addItem(.separator())
        let order = NSMenu()
        order.addItem(withTitle: "Nach vorne holen", action: #selector(forwardMenu(_:)), keyEquivalent: "")
        order.addItem(withTitle: "Nach hinten legen", action: #selector(backwardMenu(_:)), keyEquivalent: "")
        order.addItem(withTitle: "Ganz nach vorne", action: #selector(frontMenu(_:)), keyEquivalent: "")
        order.addItem(withTitle: "Ganz nach hinten", action: #selector(backMenu(_:)), keyEquivalent: "")
        for item in order.items { item.target = self }
        menu.addItem(withTitle: "Anordnen", action: nil, keyEquivalent: "").submenu = order
        menu.addItem(withTitle: selectionLocked ? "Fixierung lösen" : "Position fixieren", action: #selector(lockMenu(_:)), keyEquivalent: "")
        if selection.contains(where: { cards[$0]?.kind != .column }) {
            menu.addItem(withTitle: "In „Unsortiert“ legen", action: #selector(inboxMenu(_:)), keyEquivalent: "")
        }
        menu.addItem(withTitle: "In Board legen", action: nil, keyEquivalent: "").submenu = moveMenu()
    }

    func editBeforeForNew(_ ids: [UUID]) { setEditBefore(absent(ids)) }
}

extension CardGeometry {
    static let boardCardSize = CGSize(width: 180, height: 116)
    static let shortcutCardSize = CGSize(width: 220, height: 56)
}
