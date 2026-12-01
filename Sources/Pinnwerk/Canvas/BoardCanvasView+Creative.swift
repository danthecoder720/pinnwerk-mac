import AppKit
import SwiftData
import PinnwerkKit

/// Kreativ (Phase 10a, S-039 bis S-043): Notizzettel, Kartenfarben und Pfeile zwischen Karten.
///
/// Pfeile sind Karten der Art `.arrow` mit `fromCard` und `toCard`. So laufen sie ohne
/// Sonderweg durch Widerrufen, Kopieren, Sicherung und Import. Auf der Fläche liegen sie in
/// `arrows`/`arrowLayers` statt in `cards`/`layers`, weil sie keine eigene Fläche haben:
/// Ihre Enden folgen den Ebenen der Karten, auch während man eine Karte zieht.
extension BoardCanvasView {
    // MARK: Pfeile laden und zeichnen

    /// Gleicht die Pfeil-Ebenen mit den Pfeilen des Boards ab.
    func syncArrows(_ list: [Card]) {
        let ids = Set(list.map(\.uid))
        for id in arrowLayers.keys where !ids.contains(id) { removeArrowLayer(id) }
        for arrow in list {
            arrows[arrow.uid] = arrow
            let layer = arrowLayers[arrow.uid] ?? {
                let layer = ArrowLayer(uid: arrow.uid)
                layer.apply(appearance: effectiveAppearance)
                layer.isSelected = selection.contains(arrow.uid)
                worldLayer.addSublayer(layer)
                arrowLayers[arrow.uid] = layer
                return layer
            }()
            layer.color = CardColor.named(arrow.color)
        }
        layoutArrows(touching: nil)
    }

    func removeArrowLayer(_ id: UUID) {
        arrowLayers[id]?.removeFromSuperlayer()
        arrowLayers[id] = nil
        arrows[id] = nil
        selection.remove(id)
    }

    /// Setzt die Enden der Pfeile neu, die eine der Karten berühren (nil: alle).
    /// Liegt eine Karte nicht auf der Fläche (Fach „Unsortiert“, anderes Board), ist der Pfeil unsichtbar.
    func layoutArrows(touching ids: Set<UUID>?) {
        guard !arrows.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, arrow) in arrows {
            guard let from = arrow.fromCard, let to = arrow.toCard else { arrowLayers[id]?.update(start: nil, end: nil); continue }
            if let ids, !ids.contains(from), !ids.contains(to) { continue }
            guard let a = layers[from]?.frame, let b = layers[to]?.frame,
                  let ends = ArrowGeometry.endpoints(from: a, to: b) else {
                arrowLayers[id]?.update(start: nil, end: nil)
                continue
            }
            arrowLayers[id]?.update(start: ends.start, end: ends.end)
        }
        CATransaction.commit()
    }

    /// Der Pfeil unter dem Zeiger, mit 6 Punkten Spielraum auf dem Bildschirm.
    func arrowHit(at p: CGPoint) -> UUID? {
        let tolerance = 6 / CGFloat(viewport.zoom)
        var best: (UUID, CGFloat)?
        for (id, layer) in arrowLayers {
            guard let (a, b) = layer.segment else { continue }
            let d = ArrowGeometry.distance(from: p, toSegment: a, b)
            if d <= tolerance, d < (best?.1 ?? .infinity) { best = (id, d) }
        }
        return best?.0
    }

    /// Pfeile, die an einer der Karten hängen.
    func arrowsTouching(_ ids: Set<UUID>) -> Set<UUID> {
        Set(arrows.values.filter { arrow in
            arrow.fromCard.map(ids.contains) == true || arrow.toCard.map(ids.contains) == true
        }.map(\.uid))
    }

    /// Karten plus die Pfeile zwischen ihnen: für Kopieren, Duplizieren und ⌥-Ziehen.
    func withArrows(_ ids: Set<UUID>) -> Set<UUID> {
        let cardIDs = ids.filter { cards[$0] != nil }
        let between = arrows.values.filter { arrow in
            arrow.fromCard.map(cardIDs.contains) == true && arrow.toCard.map(cardIDs.contains) == true
        }.map(\.uid)
        return cardIDs.union(between)
    }

    // MARK: Pfeile anlegen (S-041)

    /// Werkzeug „Pfeil“ an oder aus. Solange es an ist, zieht man von Karte zu Karte.
    func setArrowMode(_ on: Bool) {
        guard let model else { return }
        if on, model.drawMode { setDrawMode(false) }
        if model.arrowMode != on { model.arrowMode = on }
        MenuState.shared.update(arrowMode: on)
        hideConnectPreview()
        window?.invalidateCursorRects(for: self)
        if on {
            if editingID != nil { endEditing() }
            selection = []
            window?.makeFirstResponder(self)
            announce("Pfeil: von einer Karte zur anderen ziehen")
            model.showNotice("Ziehe von einer Karte zur anderen. Esc beendet.")
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if model?.drawMode == true {
            addCursorRect(bounds, cursor: drawCursor)
        } else if model?.arrowMode == true {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    func showConnectPreview(from: UUID, to point: CGPoint, over: UUID?) {
        guard let a = layers[from]?.frame else { return }
        let b = over.flatMap { layers[$0]?.frame } ?? CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, layer) in layers { layer.isDropTarget = id == over }
        if let ends = ArrowGeometry.endpoints(from: a, to: b) {
            connectPreview.color = nil
            connectPreview.isSelected = false
            connectPreview.update(start: ends.start, end: ends.end)
        } else {
            connectPreview.update(start: nil, end: nil)
        }
        CATransaction.commit()
    }

    func hideConnectPreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        connectPreview.update(start: nil, end: nil)
        for layer in layers.values where layer.isDropTarget { layer.isDropTarget = false }
        CATransaction.commit()
    }

    /// Neuer Pfeil von `from` nach `to`. Gibt es ihn schon, wird er nur ausgewählt.
    @discardableResult
    func createArrow(from: UUID, to: UUID) -> Card? {
        guard from != to, let board, let context = board.modelContext,
              let a = cards[from], let b = cards[to], a.kind != .stroke, b.kind != .stroke else { return nil }
        if let existing = arrows.values.first(where: { $0.fromCard == from && $0.toCard == to }) {
            model?.showNotice("Diese Karten sind schon mit einem Pfeil verbunden.")
            if model?.arrowMode != true { selection = [existing.uid] }
            return existing
        }
        let arrow = Card(kind: .arrow, x: 0, y: 0, width: 1, height: 1)
        arrow.fromCard = from
        arrow.toCard = to
        context.insert(arrow)
        arrow.board = board
        syncArrows(Array(arrows.values) + [arrow])
        model?.scheduleSave()
        registerCreated([arrow.uid], name: "Pfeil")
        accessibilityCache = nil
        announce(arrowLabel(arrow))
        return arrow
    }

    /// „Mit Pfeil verbinden“ (⇧⌘J): zwei ausgewählte Karten, in Leserichtung.
    func connectSelection() {
        let ids = selection.filter { cards[$0] != nil && cards[$0]?.kind != .stroke }
        guard ids.count == 2 else {
            model?.showNotice("Wähle genau zwei Karten aus, um sie mit einem Pfeil zu verbinden.")
            return
        }
        let order = CardGeometry.readingOrder(items.filter { ids.contains($0.id) })
        guard order.count == 2, let arrow = createArrow(from: order[0], to: order[1]) else { return }
        selection = [arrow.uid]
    }

    /// „Richtung umkehren“ für die ausgewählten Pfeile.
    func reverseSelectedArrows() {
        let ids = selection.intersection(arrows.keys)
        guard !ids.isEmpty else { return }
        perform("Richtung umkehren", on: ids) {
            for id in ids {
                guard let arrow = arrows[id] else { continue }
                (arrow.fromCard, arrow.toCard) = (arrow.toCard, arrow.fromCard)
                arrow.modifiedAt = .now
            }
            layoutArrows(touching: nil)
        }
        model?.scheduleSave()
        accessibilityCache = nil
        announce("Richtung umgekehrt")
    }

    // MARK: Notizzettel und Farben (S-039, S-040)

    /// Werkzeug „Notiz“: Notizzettel in der zuletzt gewählten Farbe, gleich zum Schreiben.
    @discardableResult
    func createNote(at point: CGPoint? = nil, color: CardColor? = nil) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        if editingID != nil { endEditing() }
        let color = color ?? model?.noteColor ?? .sand
        let r = CardGeometry.newNoteRect(at: point ?? visibleCenter)
        let card = Card(kind: .text, x: r.minX, y: r.minY, width: r.width, height: r.height)
        card.color = color.rawValue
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

    /// Karten, denen man eine Farbe geben kann: Text, Link, Spalte, Strich, Pfeil.
    /// Board-Karten färben ihr Board (S-043).
    private var colorableSelection: Set<UUID> {
        selection.filter { id in
            if arrows[id] != nil { return true }
            guard let kind = cards[id]?.kind else { return false }
            return [.text, .link, .column, .stroke, .audio, .tasks, .shape].contains(kind)
        }
    }

    private var selectedBoardTargets: [Board] {
        selection.compactMap { cards[$0] }.filter { $0.kind == .board }.compactMap(target(of:))
    }

    var canColorSelection: Bool { !colorableSelection.isEmpty || !selectedBoardTargets.isEmpty }

    /// Farbe der Auswahl ändern, als ein Schritt zum Widerrufen.
    func setColor(_ color: CardColor?) {
        let ids = colorableSelection
        let boards = selectedBoardTargets
        guard !ids.isEmpty || !boards.isEmpty else { return }
        if !ids.isEmpty {
            perform("Farbe ändern", on: ids) {
                for id in ids {
                    guard let card = cards[id] ?? arrows[id] else { continue }
                    card.color = color?.rawValue ?? ""
                    card.modifiedAt = .now
                    if let layer = arrowLayers[id] { layer.color = color } else { refreshLayer(card) }
                }
            }
        }
        for board in boards { model?.setColor(color, of: board) }
        // Neue Notizzettel bekommen die zuletzt gewählte Farbe.
        if let color, ids.contains(where: { cards[$0]?.kind == .text }) { model?.noteColor = color }
        model?.scheduleSave()
        accessibilityCache = nil
        announce(color.map { "Farbe \($0.title)" } ?? "Ohne Farbe")
    }

    /// Die gemeinsame Farbe der Auswahl, für das Häkchen im Menü; nil bei gemischten Farben.
    private var selectionColor: String?? {
        let values = Set(colorableSelection.compactMap { (cards[$0] ?? arrows[$0])?.color }
            + selectedBoardTargets.map { CardColor.forBoard(raw: $0.color, id: $0.uid).rawValue })
        return values.count == 1 ? .some(values.first) : nil
    }

    /// Untermenü „Farbe“ für Karte, Pfeil und Menüleiste.
    func colorMenu() -> NSMenu {
        let menu = NSMenu()
        let current = selectionColor
        let none = menu.addItem(withTitle: "Ohne Farbe", action: #selector(colorMenuItem(_:)), keyEquivalent: "")
        none.image = CardPalette.swatch(nil)
        none.representedObject = ""
        none.state = current == .some("") && selectedBoardTargets.isEmpty ? .on : .off
        none.target = self
        for color in CardColor.allCases {
            let item = menu.addItem(withTitle: color.title, action: #selector(colorMenuItem(_:)), keyEquivalent: "")
            item.image = CardPalette.swatch(color)
            item.representedObject = color.rawValue
            item.state = current == .some(color.rawValue) ? .on : .off
            item.target = self
        }
        return menu
    }

    @objc func colorMenuItem(_ sender: NSMenuItem) {
        setColor((sender.representedObject as? String).flatMap(CardColor.named))
    }

    /// Kontextmenü einer Karte: „Farbe“, bei zwei Karten „Mit Pfeil verbinden“.
    func addCreativeItems(to menu: NSMenu) {
        if canColorSelection {
            menu.addItem(.separator())
            menu.addItem(withTitle: "Farbe", action: nil, keyEquivalent: "").submenu = colorMenu()
        }
        if selection.filter({ cards[$0] != nil && cards[$0]?.kind != .stroke }).count == 2 {
            menu.addItem(withTitle: "Mit Pfeil verbinden", action: #selector(connectMenu(_:)), keyEquivalent: "").target = self
        }
    }

    /// Kontextmenü eines Pfeils (S-042).
    func addArrowItems(to menu: NSMenu) {
        menu.addItem(withTitle: "Farbe", action: nil, keyEquivalent: "").submenu = colorMenu()
        menu.addItem(withTitle: "Richtung umkehren", action: #selector(reverseMenu(_:)), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Löschen", action: #selector(delete(_:)), keyEquivalent: "").target = self
    }

    @objc func connectMenu(_ sender: Any?) { connectSelection() }
    @objc func reverseMenu(_ sender: Any?) { reverseSelectedArrows() }

    // MARK: VoiceOver

    /// Kurzer Name einer Karte für Ansagen („Pfeil von „Idee“ nach „Wetter““).
    func shortName(of id: UUID?) -> String {
        guard let id, let card = cards[id] ?? liveBoardCards.first(where: { $0.uid == id }) else { return "?" }
        let raw: String = switch card.kind {
        case .text, .column, .shape: card.text
        case .sticker: "Sticker \(card.text)"
        case .link: LinkAddress.displayTitle(title: card.linkTitle, address: card.linkURL)
        case .image: card.text.isEmpty ? "Bild" : card.text
        case .board, .shortcut: target(of: card)?.name ?? "Board"
        case .arrow: "Pfeil"
        case .stroke: "Strich"
        case .audio: card.text.isEmpty ? "Audio" : card.text
        case .tasks: TaskList.decode(card.items).first?.text ?? "Aufgaben"
        case .swatch: card.text.isEmpty ? card.swatch : card.text
        case .frame: card.text.isEmpty ? "Rahmen" : card.text
        case .table: card.text.replacingOccurrences(of: "\t", with: " · ")
        case .timeline: card.text.isEmpty ? "Zeitstrahl" : card.text
        case .kanban: "Kanban"
        }
        let first = raw.split(separator: "\n").first.map(String.init) ?? ""
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Karte" : String(trimmed.prefix(40))
    }

    func arrowLabel(_ arrow: Card) -> String {
        "Pfeil von „\(shortName(of: arrow.fromCard))“ nach „\(shortName(of: arrow.toCard))“"
    }

    func arrowAccessibilityElements() -> [NSAccessibilityElement] {
        arrows.values.compactMap { arrow -> NSAccessibilityElement? in
            guard let layer = arrowLayers[arrow.uid], let (a, b) = layer.segment else { return nil }
            let id = arrow.uid
            let element = NSAccessibilityElement()
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityLabel(arrowLabel(arrow))
            element.setAccessibilityParent(self)
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).insetBy(dx: -4, dy: -4)
            element.setAccessibilityFrameInParentSpace(viewport.viewRect(fromCanvas: r, viewSize: bounds.size))
            element.setAccessibilityCustomActions([
                NSAccessibilityCustomAction(name: "Richtung umkehren") { [weak self] in
                    MainActor.assumeIsolated {
                        self?.select([id])
                        self?.reverseSelectedArrows()
                    }
                    return true
                },
                NSAccessibilityCustomAction(name: "Löschen") { [weak self] in
                    MainActor.assumeIsolated {
                        self?.select([id])
                        self?.deleteSelection()
                    }
                    return true
                },
            ])
            return element
        }
    }

    // MARK: Für den Selbsttest

    func arrowEnds(_ id: UUID) -> (CGPoint, CGPoint)? { arrowLayers[id]?.segment }
}
