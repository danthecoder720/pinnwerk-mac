import AppKit
import PinnwerkKit

/// Aufgabenlisten und Farbkarten auf der Fläche (Phase 11, S-050 bis S-052).
extension BoardCanvasView {
    // MARK: Was die Karte zeigt

    func tasksContent(of card: Card, now: Date = .now) -> CardContent {
        let items = editingID == card.uid ? (editingTasks ?? TaskList.decode(card.items)) : TaskList.decode(card.items)
        return .tasks(items.map { item in
            TaskRow(text: item.text, done: item.done,
                    due: item.done ? "" : item.due.map { TaskList.dueText($0, now: now) } ?? "",
                    overdue: TaskList.isOverdue(item, now: now))
        })
    }

    func swatchContent(of card: Card) -> CardContent {
        let color = SwatchColor(hex: card.swatch) ?? SwatchColor(hex: SwatchLayout.defaultHex)!
        return .swatch(r: color.r, g: color.g, b: color.b, name: card.text,
                       value: color.text(SwatchFormat.named(card.swatchFormat)))
    }

    // MARK: Aufgabenliste (S-050)

    /// Neue Aufgabenliste, gleich im Bearbeiten. Bleibt sie leer, verschwindet sie wieder.
    @discardableResult
    func createTaskList(at point: CGPoint? = nil) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        if editingID != nil { endEditing() }
        let center = point ?? visibleCenter
        let height = TaskLayout.height(count: 1)
        let card = Card(kind: .tasks, x: center.x - TaskLayout.width / 2, y: center.y - height / 2,
                        width: TaskLayout.width, height: height)
        card.items = TaskList.encode([TaskItem(text: "")])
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

    /// Klick auf den Kreis einer Aufgabe. true, wenn der Klick dorthin ging.
    func handleTaskClick(on id: UUID, at p: CGPoint, clickCount: Int) -> Bool {
        guard let card = cards[id], card.kind == .tasks, editingID != id else { return false }
        let r = rect(of: card)
        let items = TaskList.decode(card.items)
        let layout = TaskLayout(width: r.width, count: items.count)
        guard let index = layout.check(at: CGPoint(x: p.x - r.minX, y: p.y - r.minY), slack: 6 / viewport.zoom) else { return false }
        selection = [id]
        if clickCount == 1 { toggleTask(id, index: index) }
        return true
    }

    /// Abhaken oder wieder öffnen, ein Schritt zum Widerrufen.
    func toggleTask(_ id: UUID, index: Int) {
        guard let card = cards[id], card.kind == .tasks else { return }
        var items = TaskList.decode(card.items)
        guard items.indices.contains(index) else { return }
        items[index].done.toggle()
        let done = items[index].done
        setTaskItems(id, items, name: done ? "Aufgabe erledigt" : "Aufgabe offen")
        announce(done ? "Erledigt: \(items[index].text)" : "Offen: \(items[index].text)")
    }

    /// Aufgaben einer Liste setzen (Informationsbereich, Abhaken). `coalesce`: schnelle
    /// Änderungen hintereinander werden ein Schritt.
    func setTaskItems(_ id: UUID, _ newItems: [TaskItem], name: String, coalesce: Bool = false) {
        guard let card = cards[id], card.kind == .tasks else { return }
        let change = {
            card.items = TaskList.encode(newItems)
            card.modifiedAt = .now
            self.fitTaskList(card)
        }
        if coalesce { changeCoalesced(id, name: name, change) } else { perform(name, on: [id], change) }
        accessibilityCache = nil
    }

    /// Die Höhe folgt der Zahl der Aufgaben.
    func fitTaskList(_ card: Card, count: Int? = nil) {
        let n = count ?? TaskList.decode(card.items).count
        let height = TaskLayout.height(count: n)
        if let column = card.columnUID, isInColumn(card) {
            card.height = height
            relayoutColumn(column)
        } else {
            setRect(of: card, to: CGRect(x: card.x, y: card.y, width: card.width, height: height))
        }
        refreshLayer(card)
        model?.scheduleSave()
    }

    // MARK: Farbkarte (S-052)

    /// Neue Farbkarte in der Farbe der zuletzt gewählten; öffnet den Informationsbereich.
    @discardableResult
    func createSwatch(at point: CGPoint? = nil, hex: String? = nil) -> Card? {
        guard board != nil else { return nil }
        if editingID != nil { endEditing() }
        let center = point ?? visibleCenter
        let size = SwatchLayout.size
        let card = Card(kind: .swatch, x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        card.swatch = hex ?? model?.lastSwatch ?? SwatchLayout.defaultHex
        card.swatchFormat = SwatchFormat.hex.rawValue
        insertCard(card)
        selection = [card.uid]
        updateAccessibility()
        registerCreated([card.uid], name: "Neue Farbkarte")
        model?.inspectorOpen = true
        announce("Farbkarte \(card.swatch) angelegt")
        return card
    }

    func setSwatch(_ id: UUID, _ color: SwatchColor, coalesce: Bool = false) {
        guard let card = cards[id], card.kind == .swatch, card.swatch != color.hex else { return }
        let change = {
            card.swatch = color.hex
            card.modifiedAt = .now
            self.refreshLayer(card)
            self.model?.scheduleSave()
        }
        if coalesce { changeCoalesced(id, name: "Farbe ändern", change) } else { perform("Farbe ändern", on: [id], change) }
        model?.lastSwatch = color.hex
        accessibilityCache = nil
    }

    func setSwatchFormat(_ id: UUID, _ format: SwatchFormat) {
        guard let card = cards[id], card.kind == .swatch, SwatchFormat.named(card.swatchFormat) != format else { return }
        perform("Farbformat ändern", on: [id]) {
            card.swatchFormat = format.rawValue
            card.modifiedAt = .now
            refreshLayer(card)
            model?.scheduleSave()
        }
    }

    /// Pipette des Systems: Farbe irgendwo auf dem Bildschirm aufnehmen, auch aus Bildern auf dem Board.
    func sampleColor(for id: UUID) {
        guard cards[id]?.kind == .swatch else { return }
        colorSampler { [weak self] color in
            guard let self, let color else { return }
            self.setSwatch(id, color)
            self.announce("Farbe \(color.hex) aufgenommen")
        }
    }

    func copySwatchValue(_ id: UUID) {
        guard let card = cards[id], card.kind == .swatch, let color = SwatchColor(hex: card.swatch) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(color.text(SwatchFormat.named(card.swatchFormat)), forType: .string)
        announce("Farbwert kopiert")
    }

    // MARK: Schritte zusammenfassen (Informationsbereich)

    /// Eine Änderung, die oft hintereinander kommt (Farbwähler, Datum): Der Zustand vorher wird
    /// beim ersten Mal gemerkt, eingetragen wird der Schritt, wenn eine halbe Sekunde Ruhe ist.
    func changeCoalesced(_ id: UUID, name: String, _ change: () -> Void) {
        if let pending = pendingChange, pending.id != id || pending.name != name { commitPendingChange() }
        if pendingChange == nil { pendingChange = (id, name, snapshot([id])) }
        change()
        changeCommitter.schedule()
    }

    func commitPendingChange() {
        guard let pending = pendingChange else { return }
        pendingChange = nil
        registerStep(pending.name, before: pending.before, after: snapshot([pending.id]))
    }
}

/// Die Pipette von macOS (NSColorSampler), als sRGB.
@MainActor func systemColorSampler(_ done: @escaping @MainActor (SwatchColor?) -> Void) {
    NSColorSampler().show { color in
        let picked = color?.usingColorSpace(.sRGB).map {
            SwatchColor(r: Double($0.redComponent), g: Double($0.greenComponent), b: Double($0.blueComponent))
        }
        Task { @MainActor in done(picked) }
    }
}
