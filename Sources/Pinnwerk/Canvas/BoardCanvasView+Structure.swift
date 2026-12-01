import AppKit
import PinnwerkKit

// Ordnen und Denken (S-062 bis S-068): Einfügen mit Verstand, automatisch anordnen und
// Hilfslinien, Mindmap, Rahmen, Tabelle, Zeitstrahl, Kanban. Die Rechnungen stehen in
// PinnwerkKit/Structure.swift; hier nur, was die Fläche damit tut.

/// Ablagestelle beim Ziehen eines Kanban-Eintrags.
struct KanbanTarget: Equatable {
    var lane: Int
    var index: Int
}

extension BoardCanvasView {
    // MARK: Neue Karten (S-065 bis S-068)

    /// Rahmen um die Auswahl oder, ohne Auswahl, in der Mitte. Liegt ganz hinten; der Titel ist gleich im Bearbeiten.
    @discardableResult
    func createFrame(edit: Bool = true) -> Card? {
        guard board != nil else { return nil }
        if editingID != nil { endEditing() }
        let around = selection.compactMap { cards[$0] }.filter { $0.kind != .frame || selection.count == 1 }.map { rect(of: $0) }
        let r: CGRect
        if around.isEmpty {
            let c = visibleCenter
            r = CGRect(x: c.x - 180, y: c.y - 120, width: 360, height: 240)
        } else {
            r = FrameGeometry.enclosing(around)
        }
        let card = Card(kind: .frame, x: r.minX, y: r.minY, width: r.width, height: r.height)
        card.color = CardColor.sky.rawValue
        insertCard(card)
        card.zIndex = (items.filter { $0.id != card.uid }.map(\.z).min() ?? 1) - 1
        refreshLayer(card)
        selection = [card.uid]
        updateAccessibility()
        if edit {
            editBeforeForNew([card.uid])
            beginEditing(card.uid)
        } else {
            registerCreated([card.uid], name: "Neuer Rahmen")
        }
        return card
    }

    /// Tabelle, Zeitstrahl oder Kanban mit einem Beispiel, ausgewählt in der Mitte.
    @discardableResult
    func createStructured(_ kind: CardKind, at point: CGPoint? = nil) -> Card? {
        guard board != nil, [.table, .timeline, .kanban].contains(kind) else { return nil }
        if editingID != nil { endEditing() }
        let text: String
        let size: CGSize
        switch kind {
        case .table:
            text = TableData.standard
            size = CGSize(width: 280, height: 120)
        case .timeline:
            text = Timeline.standard
            size = TimelineLayout.size
        default:
            text = KanbanBoard.standard.replacingOccurrences(of: "# Offen", with: "# Offen\nIdeen sammeln")
            size = KanbanLayout.size(for: KanbanBoard.parse(text))
        }
        let c = point ?? visibleCenter
        let card = Card(kind: kind, x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
        card.text = text
        fitStructured(card)
        insertCard(card)
        selection = [card.uid]
        updateAccessibility()
        let name = switch kind {
        case .table: "Neue Tabelle"
        case .timeline: "Neuer Zeitstrahl"
        default: "Neues Kanban"
        }
        registerCreated([card.uid], name: name)
        announce("\(name.replacingOccurrences(of: "Neue ", with: "").replacingOccurrences(of: "Neuer ", with: "").replacingOccurrences(of: "Neues ", with: "")) angelegt")
        return card
    }

    /// Tabelle und Kanban: Die Höhe folgt dem Inhalt, die Breite hat ein Minimum.
    func fitStructured(_ card: Card) {
        switch card.kind {
        case .table:
            let table = TableData.parse(card.text)
            card.height = TableLayout.height(rows: table.rows.count, sums: table.hasSums && table.rows.count > 1)
            card.width = max(card.width, structuredMinWidth(card))
        case .kanban:
            card.height = KanbanLayout.size(for: KanbanBoard.parse(card.text)).height
            card.width = max(card.width, structuredMinWidth(card))
        default:
            break
        }
    }

    func structuredMinWidth(_ card: Card) -> Double {
        switch card.kind {
        case .table: max(TableLayout.minWidth, Double(TableData.parse(card.text).columns) * 56 + 2 * TableLayout.inset)
        case .kanban: Double(KanbanBoard.parse(card.text).lanes.count) * 96 + 2 * KanbanLayout.inset
        default: 160
        }
    }

    // MARK: Rahmen (S-065)

    /// Karten, die ganz im Rahmen liegen (ohne den Rahmen selbst und ohne Pfeile).
    func frameMembers(of id: UUID) -> [UUID] {
        guard let frame = cards[id], frame.kind == .frame else { return [] }
        return FrameGeometry.members(of: rect(of: frame), in: items, excluding: [id])
    }

    // MARK: Hilfslinien (S-063)

    /// Einrasten beim Ziehen. Gibt den zusätzlichen Versatz zurück und zeigt die Linien.
    func snapMove(ids: [UUID], original: [UUID: CGRect], dx: Double, dy: Double, enabled: Bool) -> CGSize {
        let rects = ids.compactMap { original[$0] }
        guard enabled, snapping, !rects.isEmpty, ids.count <= 200 else {
            snapOffset = .zero
            showGuides([])
            return .zero
        }
        let moving = rects.dropFirst().reduce(rects[0]) { $0.union($1) }.offsetBy(dx: dx, dy: dy)
        let skip = Set(ids)
        let topLeft = viewport.canvasPoint(fromView: .zero, viewSize: bounds.size)
        let bottomRight = viewport.canvasPoint(fromView: CGPoint(x: bounds.width, y: bounds.height), viewSize: bounds.size)
        let visible = CGRect(x: min(topLeft.x, bottomRight.x), y: min(topLeft.y, bottomRight.y),
                             width: abs(bottomRight.x - topLeft.x), height: abs(bottomRight.y - topLeft.y)).insetBy(dx: -200, dy: -200)
        let others = items.filter { item in
            !skip.contains(item.id) && visible.intersects(item.rect) && cards[item.id]?.kind != .stroke
        }.map(\.rect)
        let result = Snap.snap(moving, to: others, threshold: 6 / max(viewport.zoom, 0.1))
        snapOffset = CGSize(width: result.dx, height: result.dy)
        showGuides(result.guides)
        return snapOffset
    }

    func showGuides(_ guides: [Snap.Guide]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if guides.isEmpty {
            guideLayer.isHidden = true
        } else {
            let path = CGMutablePath()
            for g in guides {
                let a = g.vertical ? CGPoint(x: g.position, y: g.from) : CGPoint(x: g.from, y: g.position)
                let b = g.vertical ? CGPoint(x: g.position, y: g.to) : CGPoint(x: g.to, y: g.position)
                let va = viewport.viewRect(fromCanvas: CGRect(origin: a, size: .zero), viewSize: bounds.size).origin
                let vb = viewport.viewRect(fromCanvas: CGRect(origin: b, size: .zero), viewSize: bounds.size).origin
                path.move(to: va)
                path.addLine(to: vb)
            }
            effectiveAppearance.performAsCurrentDrawingAppearance {
                guideLayer.strokeColor = NSColor.controlAccentColor.cgColor
            }
            guideLayer.frame = bounds
            guideLayer.path = path
            guideLayer.isHidden = false
        }
        CATransaction.commit()
    }

    var guidesVisible: Bool { !guideLayer.isHidden }

    // MARK: Automatisch anordnen (S-063)

    /// Ordnet die ausgewählten Karten an: ein Schritt zum Widerrufen.
    func arrangeSelection(_ mode: Arrange.Mode) {
        let chosen = selection.compactMap { cards[$0] }.filter { !$0.locked && !isInColumn($0) }
        guard chosen.count >= mode.minimumCount else {
            model?.showNotice(mode.minimumCount == 3 ? "Wähle mindestens drei Karten zum Verteilen aus." : "Wähle mindestens zwei Karten aus.")
            return
        }
        if editingID != nil { endEditing() }
        let before = trackAll()
        let layout = Arrange.layout(chosen.map { CardGeometry.Item(id: $0.uid, rect: rect(of: $0), z: $0.zIndex) }, mode: mode)
        for card in chosen {
            guard let r = layout[card.uid], r != rect(of: card) else { continue }
            // Ein Rahmen nimmt seine Karten mit.
            if card.kind == .frame {
                let dx = r.minX - card.x, dy = r.minY - card.y
                for id in frameMembers(of: card.uid) where !selection.contains(id) {
                    if let m = cards[id], !m.locked { setRect(of: m, to: rect(of: m).offsetBy(dx: dx, dy: dy)) }
                }
            }
            setRect(of: card, to: r)
        }
        relayoutColumns(chosen.filter { $0.kind == .column }.map(\.uid))
        layoutArrows(touching: nil)
        registerDiff(mode.title, before: before)
        announce(mode.title)
    }

    @objc func arrangeMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = Arrange.Mode(rawValue: raw) { arrangeSelection(mode) }
    }

    // MARK: Mindmap (S-064)

    func setMindmapMode(_ on: Bool) {
        guard let model, model.mindmapMode != on else { return }
        model.mindmapMode = on
        announce(on ? "Mindmap-Modus an: Tab legt eine Kind-Karte an, Return eine Geschwister-Karte" : "Mindmap-Modus aus")
        if on { model.showNotice("Mindmap: Tab legt eine Kind-Karte an, Return eine Geschwister-Karte, ⌥↩ eine neue Zeile.") }
    }

    /// Neue Mindmap: ein Thema in der Mitte, gleich im Bearbeiten; der Mindmap-Modus geht an.
    @discardableResult
    func createMindmap() -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        if editingID != nil { endEditing() }
        setMindmapMode(true)
        let c = visibleCenter
        let size = Mindmap.nodeSize
        let card = Card(kind: .text, x: c.x - size.width / 2 - 160, y: c.y - size.height / 2, width: size.width, height: size.height)
        card.color = CardColor.sky.rawValue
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

    /// Tasten im Editor: im Mindmap-Modus Tab (Kind) und Return (Geschwister).
    func editorCommand(_ selector: Selector, editing id: UUID) -> Bool {
        guard model?.mindmapMode == true, let card = cards[id], card.kind == .text || card.kind == .shape, !isInColumn(card) else {
            return false
        }
        let child: Bool
        switch selector {
        case #selector(NSResponder.insertTab(_:)): child = true
        case #selector(NSResponder.insertNewline(_:)): child = false
        default: return false
        }
        // Erst nach dem Tastendruck: Der Editor verschwindet dabei.
        DispatchQueue.main.async { [weak self] in self?.addMindmapNode(from: id, child: child) }
        return true
    }

    /// Kinder je Karte aus den Pfeilen des Boards, von oben nach unten.
    func mindmapChildren() -> [UUID: [UUID]] {
        let pairs = arrows.values.compactMap { a -> (from: UUID, to: UUID)? in
            guard let f = a.fromCard, let t = a.toCard, cards[f] != nil, cards[t] != nil else { return nil }
            return (f, t)
        }
        return Mindmap.children(arrows: pairs) { a, b in
            (self.cards[a]?.y ?? 0, self.cards[a]?.x ?? 0) < (self.cards[b]?.y ?? 0, self.cards[b]?.x ?? 0)
        }
    }

    /// Kind- oder Geschwister-Karte mit Pfeil; der Baum ordnet sich neu. Anlegen, Pfeil, Anordnen
    /// und das erste Tippen sind ein Schritt; bleibt die Karte leer, verschwindet sie samt Pfeil.
    @discardableResult
    func addMindmapNode(from id: UUID, child: Bool) -> Card? {
        if editingID != nil { endEditing() }
        guard let board, let context = board.modelContext, let from = cards[id] else { return nil }
        var children = mindmapChildren()
        let parentOf = children.reduce(into: [UUID: UUID]()) { result, entry in for c in entry.value { result[c] = entry.key } }
        let parentID = child ? id : (parentOf[id] ?? id)
        guard let parent = cards[parentID] else { return nil }
        let siblings = children[parentID] ?? []
        let lowest = siblings.compactMap { cards[$0] }.map { $0.y + $0.height }.max() ?? parent.y
        let size = Mindmap.nodeSize
        let node = Card(kind: .text, x: parent.x + parent.width + Mindmap.horizontalGap, y: lowest + Mindmap.verticalGap,
                        width: size.width, height: size.height)
        node.color = from.color
        node.font = from.font
        node.zIndex = CardGeometry.frontZ(items)
        context.insert(node)
        node.board = board
        addLayer(for: node)
        let arrow = Card(kind: .arrow, x: 0, y: 0, width: 1, height: 1)
        arrow.fromCard = parentID
        arrow.toCard = node.uid
        arrow.color = from.color
        context.insert(arrow)
        arrow.board = board
        syncArrows(Array(arrows.values) + [arrow])
        // Neu ordnen, ab der Wurzel; fixierte Karten bleiben liegen.
        children = mindmapChildren()
        let root = Mindmap.root(of: parentID, children: children)
        var sizes: [UUID: CGSize] = [:]
        for card in cards.values { sizes[card.uid] = CGSize(width: card.width, height: card.height) }
        var moved: [UUID: CardSnapshot?] = absent([arrow.uid])
        if let rootCard = cards[root] {
            let layout = Mindmap.layout(root: root, at: rect(of: rootCard), children: children, sizes: sizes)
            for (nid, r) in layout {
                guard let c = cards[nid], !c.locked, rect(of: c) != r else { continue }
                if nid != node.uid { moved[nid] = CardSnapshot(c) }
                setRect(of: c, to: r)
            }
        }
        layoutArrows(touching: nil)
        selection = [node.uid]
        model?.scheduleSave()
        setEditBefore(absent([node.uid]))
        setEditExtra(moved)
        beginEditing(node.uid)
        updateAccessibility()
        return node
    }

    // MARK: Kanban (S-068)

    func beginKanbanDrag(on id: UUID, at p: CGPoint) -> Bool {
        guard let card = cards[id], card.kind == .kanban, !card.locked, editingID != id else { return false }
        let board = KanbanBoard.parse(card.text)
        let r = rect(of: card)
        guard let hit = KanbanLayout(board: board, size: r.size).item(at: CGPoint(x: p.x - r.minX, y: p.y - r.minY)) else { return false }
        selection = [id]
        drag = .kanban(id: id, lane: hit.lane, index: hit.index, original: board, to: nil)
        return true
    }

    /// Vorschau: Der Eintrag steht schon an der neuen Stelle.
    func continueKanbanDrag(_ id: UUID, lane: Int, index: Int, original: KanbanBoard, at p: CGPoint) -> KanbanTarget? {
        guard let card = cards[id] else { return nil }
        let r = rect(of: card)
        guard let drop = KanbanLayout(board: original, size: r.size).drop(at: CGPoint(x: p.x - r.minX, y: p.y - r.minY)) else { return nil }
        var preview = original
        preview.move(lane: lane, index: index, toLane: drop.lane, at: drop.index)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers[id]?.setContent(.kanban(preview))
        CATransaction.commit()
        NSCursor.closedHand.set()
        return KanbanTarget(lane: drop.lane, index: drop.index)
    }

    func finishKanbanDrag(_ id: UUID, lane: Int, index: Int, original: KanbanBoard, to: KanbanTarget?) {
        NSCursor.arrow.set()
        guard let card = cards[id] else { return }
        guard let to else {
            refreshLayer(card)
            return
        }
        moveKanbanItem(id, lane: lane, index: index, toLane: to.lane, at: to.index)
    }

    /// Einen Eintrag weiterschieben: ein Schritt „Aufgabe verschieben“.
    func moveKanbanItem(_ id: UUID, lane: Int, index: Int, toLane: Int, at target: Int) {
        guard let card = cards[id], card.kind == .kanban else { return }
        var board = KanbanBoard.parse(card.text)
        let item = board.lanes.indices.contains(lane) && board.lanes[lane].items.indices.contains(index) ? board.lanes[lane].items[index] : nil
        board.move(lane: lane, index: index, toLane: toLane, at: target)
        guard board.text != card.text, let item else {
            refreshLayer(card)
            return
        }
        perform("Aufgabe verschieben", on: [id]) {
            card.text = board.text
            card.modifiedAt = .now
            fitStructured(card)
            refreshLayer(card)
        }
        model?.scheduleSave()
        accessibilityCache = nil
        announce("„\(item)“ nach \(board.lanes[toLane].title)")
    }

    // MARK: Einfügen mit Verstand (S-062)

    /// Mehrzeiliger Text: Liste → Aufgabenliste, nur Adressen → Linkkarten, Tabulatoren → Tabelle.
    /// nil: einfach eine Textkarte.
    func insertSmartText(_ text: String, at point: CGPoint, name: String) -> Bool {
        switch SmartPaste.classify(text) {
        case .text:
            return false
        case .list(let lines):
            guard let board, let context = board.modelContext else { return false }
            let tasks = lines.map { line -> TaskItem in
                var item = TaskItem(text: line.text)
                item.done = line.done
                return item
            }
            let height = TaskLayout.height(count: tasks.count)
            let card = Card(kind: .tasks, x: point.x - TaskLayout.width / 2, y: point.y - height / 2, width: TaskLayout.width, height: height)
            card.items = TaskList.encode(tasks)
            card.zIndex = CardGeometry.frontZ(items)
            context.insert(card)
            card.board = board
            addLayer(for: card)
            selection = [card.uid]
            updateAccessibility()
            model?.scheduleSave()
            registerCreated([card.uid], name: name)
            announce("Als Aufgabenliste eingesetzt, \(tasks.count) Aufgaben")
            return true
        case .links(let urls):
            guard let board, let context = board.modelContext else { return false }
            let size = CardGeometry.linkCardSize
            var ids: [UUID] = []
            let top = point.y - (Double(urls.count) * (size.height + 16)) / 2
            for (i, url) in urls.enumerated() {
                let isSpotify = SpotifyLink.uri(for: url.absoluteString) != nil
                let s = isSpotify ? MediaCardLayout.size : size
                let card = Card(kind: .link, x: point.x - s.width / 2, y: top + Double(i) * (size.height + 16), width: s.width, height: s.height)
                card.linkURL = url.absoluteString
                card.zIndex = CardGeometry.frontZ(items)
                context.insert(card)
                card.board = board
                addLayer(for: card)
                ids.append(card.uid)
            }
            selection = Set(ids)
            updateAccessibility()
            model?.scheduleSave()
            registerCreated(ids, name: name)
            for id in ids { loadPreview(id) }
            announce("\(ids.count) Links eingesetzt")
            return true
        case .table(let raw):
            guard board != nil else { return false }
            let card = Card(kind: .table, x: point.x - 160, y: point.y - 60, width: 320, height: 120)
            card.text = raw
            fitStructured(card)
            card.y = point.y - card.height / 2
            insertCard(card)
            selection = [card.uid]
            updateAccessibility()
            registerCreated([card.uid], name: name)
            announce("Als Tabelle eingesetzt")
            return true
        }
    }

    /// ⌥⇧⌘V: immer als eine Textkarte, ohne Erkennen.
    @objc func pasteAsText(_ sender: Any?) {
        let center = visibleCenter
        Task { _ = await insertContents(of: .general, at: center, plain: true) }
    }
}
