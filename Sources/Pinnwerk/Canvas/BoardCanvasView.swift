import AppKit
import QuartzCore
import SwiftData
import SwiftUI
import PinnwerkKit

/// Die Fläche eines Boards (S-005 bis S-012). Eigenes AppKit-Bedienelement, weil das
/// System keine freie, zoombare Fläche hat. Karten sind Core-Animation-Ebenen in einer
/// gemeinsamen „Welt“-Ebene; Verschieben und Zoomen ändern nur deren Transformation.
/// Beim Ziehen bewegt sich nur die Ebene, ins Datenmodell wird erst beim Loslassen geschrieben.
final class BoardCanvasView: NSView {
    weak var model: AppModel?
    private(set) var board: Board?
    private(set) var viewport = Viewport()

    private let grid = DotGridLayer()
    private let world = CALayer()
    private var layers: [UUID: CardLayer] = [:]
    private var cards: [UUID: Card] = [:]
    private(set) var selection: Set<UUID> = [] { didSet { selectionChanged(from: oldValue) } }
    private(set) var editingID: UUID?
    private var editor: CardEditor?

    private enum Drag {
        case move(ids: [UUID], start: CGPoint, original: [UUID: CGRect], moved: Bool)
        case resize(id: UUID, original: CGRect)
        case pan(last: CGPoint)
    }
    private var drag: Drag?
    private var spaceHeld = false
    private lazy var settle = Debouncer(delay: .milliseconds(180)) { [weak self] in self?.viewportSettled() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        world.anchorPoint = .zero
        world.actions = ["transform": NSNull(), "sublayers": NSNull()]
        layer?.addSublayer(grid)
        layer?.addSublayer(world)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    // MARK: Board laden

    /// Zeigt `board`. Speichert vorher den Ausschnitt des bisherigen Boards (S-007).
    func show(_ board: Board?) {
        guard board?.uid != self.board?.uid else { return }
        endEditing()
        storeViewport()
        self.board = board
        selection = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.values.forEach { $0.removeFromSuperlayer() }
        layers = [:]
        cards = [:]
        culledAt = nil
        if let board {
            viewport = Viewport(centerX: board.viewportX, centerY: board.viewportY, zoom: board.zoom)
            for card in board.cards.sorted(by: { $0.zIndex < $1.zIndex }) { addLayer(for: card) }
        }
        applyViewport(settled: true)
        cullIfNeeded(force: true)
        CATransaction.commit()
        updateAccessibility()
    }

    /// Lädt die Karten neu, wenn sich das Datenmodell von außen geändert hat.
    func reloadCards() {
        guard let board else { return }
        let current = Set(board.cards.map(\.uid))
        for id in layers.keys where !current.contains(id) { removeLayer(id) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for card in board.cards.sorted(by: { $0.zIndex < $1.zIndex }) {
            if layers[card.uid] == nil { addLayer(for: card) } else { refresh(card) }
        }
        CATransaction.commit()
        updateAccessibility()
    }

    private func addLayer(for card: Card) {
        let layer = CardLayer(uid: card.uid)
        layer.apply(appearance: effectiveAppearance, highContrast: highContrast)
        layer.setZoom(viewport.zoom, backingScale: backingScale)
        layer.zPosition = CGFloat(card.zIndex)
        layer.update(frame: rect(of: card), text: card.text)
        if let culledAt, bounds.width > 0 {
            let visible = culledAt.visibleCanvasRect(viewSize: bounds.size)
            layer.isNearScreen = visible.insetBy(dx: -visible.width, dy: -visible.height).intersects(rect(of: card))
        }
        world.addSublayer(layer)
        layers[card.uid] = layer
        cards[card.uid] = card
    }

    private func removeLayer(_ id: UUID) {
        layers[id]?.removeFromSuperlayer()
        layers[id] = nil
        cards[id] = nil
        selection.remove(id)
    }

    private func refresh(_ card: Card) {
        guard let layer = layers[card.uid] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = CGFloat(card.zIndex)
        layer.update(frame: rect(of: card), text: card.text)
        CATransaction.commit()
    }

    private func rect(of card: Card) -> CGRect {
        CGRect(x: card.x, y: card.y, width: card.width, height: card.height)
    }

    private var items: [CardGeometry.Item] {
        cards.values.map { CardGeometry.Item(id: $0.uid, rect: rect(of: $0), z: $0.zIndex) }
    }

    private var backingScale: CGFloat { window?.backingScaleFactor ?? 2 }
    private var highContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    // MARK: Ausschnitt

    func setViewport(_ new: Viewport, animated: Bool = false) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion {
            viewport = new
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            let anim = CABasicAnimation(keyPath: "transform")
            anim.fromValue = world.presentation()?.transform ?? world.transform
            world.add(anim, forKey: "zoom")
            applyViewport(settled: false)
            CATransaction.commit()
        } else {
            viewport = new
            applyViewport(settled: false)
        }
    }

    private func applyViewport(settled: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = bounds.size
        let z = CGFloat(viewport.zoom)
        let tx = size.width / 2 - CGFloat(viewport.centerX) * z
        let ty = size.height / 2 - CGFloat(viewport.centerY) * z
        world.transform = CATransform3DScale(CATransform3DMakeTranslation(tx, ty, 0), z, z, 1)
        cullIfNeeded()
        grid.frame = bounds
        grid.contentsScale = backingScale
        grid.viewport = viewport
        CATransaction.commit()
        layoutEditor()
        if settled { viewportSettled() } else { settle.schedule() }
    }

    /// Viewport beim letzten Abgleich, welche Karten in Sichtweite liegen.
    private var culledAt: Viewport?

    /// Gibt Karten im sichtbaren Bereich plus einem Fenster Vorlauf je Richtung zum
    /// Zeichnen frei. Neu berechnet, wenn sich der Ausschnitt um ein halbes Fenster
    /// verschoben oder die Zoomstufe stark geändert hat.
    private func cullIfNeeded(force: Bool = false) {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else {
            // Noch keine Größe (Fenster öffnet gerade): später neu prüfen.
            culledAt = nil
            return
        }
        if !force, let last = culledAt {
            let movedX = abs(last.centerX - viewport.centerX) * viewport.zoom
            let movedY = abs(last.centerY - viewport.centerY) * viewport.zoom
            let ratio = viewport.zoom / last.zoom
            if movedX < Double(size.width) / 2, movedY < Double(size.height) / 2, ratio > 0.67, ratio < 1.5 { return }
        }
        culledAt = viewport
        let visible = viewport.visibleCanvasRect(viewSize: size)
        let near = visible.insetBy(dx: -visible.width, dy: -visible.height)
        for (id, layer) in layers {
            guard let card = cards[id] else { continue }
            layer.isNearScreen = near.intersects(rect(of: card))
        }
    }

    /// Nach dem Verschieben oder Zoomen: Text scharf rastern, Ränder anpassen, Ausschnitt merken.
    private func viewportSettled() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = backingScale
        for layer in layers.values { layer.setZoom(viewport.zoom, backingScale: scale) }
        CATransaction.commit()
        if model?.zoomPercent != viewport.percent { model?.zoomPercent = viewport.percent }
        storeViewport()
        accessibilityCache = nil
    }

    private func storeViewport() {
        guard let board else { return }
        if board.viewportX != viewport.centerX { board.viewportX = viewport.centerX }
        if board.viewportY != viewport.centerY { board.viewportY = viewport.centerY }
        if board.zoom != viewport.zoom { board.zoom = viewport.zoom }
        model?.scheduleSave()
    }

    private var lastLayoutSize = CGSize.zero

    override func layout() {
        super.layout()
        applyViewport(settled: false)
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            cullIfNeeded(force: true)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        viewportSettled()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            grid.dotColor = (highContrast ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor)
                .withAlphaComponent(highContrast ? 0.8 : 0.5).cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers.values { layer.apply(appearance: effectiveAppearance, highContrast: highContrast) }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        viewDidChangeEffectiveAppearance()
    }

    func zoom(by factor: Double, around point: CGPoint) {
        var v = viewport
        v.setZoom(viewport.zoom * factor, around: point, viewSize: bounds.size)
        setViewport(v)
    }

    func zoomStep(up: Bool) {
        var v = viewport
        v.setZoom(viewport.nextStep(up: up), around: CGPoint(x: bounds.midX, y: bounds.midY), viewSize: bounds.size)
        setViewport(v, animated: true)
    }

    func zoomToActualSize() {
        var v = viewport
        v.setZoom(1, around: CGPoint(x: bounds.midX, y: bounds.midY), viewSize: bounds.size)
        setViewport(v, animated: true)
    }

    func zoomToFit() {
        let rects = cards.values.map(rect(of:))
        guard !rects.isEmpty else { return zoomToActualSize() }
        setViewport(Viewport.fitting(rects, viewSize: bounds.size), animated: true)
    }

    private func canvasPoint(_ event: NSEvent) -> CGPoint {
        viewport.canvasPoint(fromView: convert(event.locationInWindow, from: nil), viewSize: bounds.size)
    }

    // MARK: Trackpad und Maus

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8
            zoom(by: exp(Double(delta) * 0.01), around: convert(event.locationInWindow, from: nil))
            return
        }
        var dx = Double(event.scrollingDeltaX)
        var dy = Double(event.scrollingDeltaY)
        if !event.hasPreciseScrollingDeltas { dx *= 16; dy *= 16 }
        var v = viewport
        v.pan(byViewDelta: dx, dy)
        setViewport(v)
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + Double(event.magnification), around: convert(event.locationInWindow, from: nil))
    }

    override func smartMagnify(with event: NSEvent) {
        if abs(viewport.zoom - 1) < 0.01 { zoomToFit() } else { zoomToActualSize() }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPoint = convert(event.locationInWindow, from: nil)
        let p = canvasPoint(event)
        if editingID != nil { endEditing() }

        if spaceHeld {
            drag = .pan(last: viewPoint)
            NSCursor.closedHand.set()
            return
        }
        let hit = CardGeometry.topmost(at: p, in: items)
        if event.clickCount == 2 {
            if let hit { beginEditing(hit) } else { createTextCard(at: p) }
            return
        }
        guard let hit else {
            selection = []
            return
        }
        if selection.count == 1, selection.contains(hit), let card = cards[hit],
           CardGeometry.isOnHandle(p, of: rect(of: card), zoom: viewport.zoom) {
            drag = .resize(id: hit, original: rect(of: card))
            return
        }
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
            if selection.contains(hit) { selection.remove(hit) } else { selection.insert(hit) }
            if !selection.contains(hit) { return }
        } else if !selection.contains(hit) {
            selection = [hit]
        }
        let ids = Array(selection)
        var original: [UUID: CGRect] = [:]
        for id in ids { if let c = cards[id] { original[id] = rect(of: c) } }
        drag = .move(ids: ids, start: p, original: original, moved: false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        switch drag {
        case .pan(let last):
            let now = convert(event.locationInWindow, from: nil)
            var v = viewport
            v.pan(byViewDelta: Double(now.x - last.x), Double(now.y - last.y))
            setViewport(v)
            self.drag = .pan(last: now)
        case .move(let ids, let start, let original, let moved):
            let p = canvasPoint(event)
            let dx = p.x - start.x, dy = p.y - start.y
            if !moved {
                // S-010: Eine gezogene Karte kommt nach vorne.
                var z = CardGeometry.frontZ(items)
                for id in ids.sorted(by: { (cards[$0]?.zIndex ?? 0) < (cards[$1]?.zIndex ?? 0) }) {
                    cards[id]?.zIndex = z
                    layers[id]?.zPosition = CGFloat(z)
                    z += 1
                }
                NSCursor.closedHand.push()
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for id in ids {
                guard let r = original[id], let card = cards[id] else { continue }
                layers[id]?.update(frame: r.offsetBy(dx: dx, dy: dy), text: card.text)
            }
            CATransaction.commit()
            self.drag = .move(ids: ids, start: start, original: original, moved: true)
        case .resize(let id, let original):
            guard let card = cards[id] else { return }
            let r = CardGeometry.resized(original, bottomRight: canvasPoint(event))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layers[id]?.update(frame: r, text: card.text)
            CATransaction.commit()
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil }
        guard let drag else { return }
        switch drag {
        case .pan:
            if spaceHeld { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
        case .move(let ids, let start, let original, let moved):
            guard moved else { return }
            NSCursor.pop()
            let p = canvasPoint(event)
            for id in ids {
                guard let r = original[id], let card = cards[id] else { continue }
                setRect(of: card, to: r.offsetBy(dx: p.x - start.x, dy: p.y - start.y))
            }
            announce("Bewegt")
        case .resize(let id, let original):
            guard let card = cards[id] else { return }
            setRect(of: card, to: CardGeometry.resized(original, bottomRight: canvasPoint(event)))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = canvasPoint(event)
        if let hit = CardGeometry.topmost(at: p, in: items), !selection.contains(hit) { selection = [hit] }
        super.rightMouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = canvasPoint(event)
        let menu = NSMenu()
        if let hit = CardGeometry.topmost(at: p, in: items) {
            menu.addItem(withTitle: "Bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                .representedObject = hit
            menu.addItem(.separator())
            menu.addItem(withTitle: "Löschen", action: #selector(delete(_:)), keyEquivalent: "")
        } else {
            let item = menu.addItem(withTitle: "Neue Textkarte", action: #selector(newTextCardHere(_:)), keyEquivalent: "")
            item.representedObject = NSValue(point: p)
            menu.addItem(.separator())
            menu.addItem(withTitle: "Alles zeigen", action: #selector(zoomToFitMenu(_:)), keyEquivalent: "")
        }
        for item in menu.items { item.target = self }
        return menu
    }

    @objc private func editSelectedMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { beginEditing(id) }
    }

    @objc private func newTextCardHere(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? NSValue { createTextCard(at: value.pointValue) }
    }

    @objc private func zoomToFitMenu(_ sender: Any?) { zoomToFit() }

    // MARK: Tastatur

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 49: // Leertaste: halten und ziehen verschiebt die Fläche
            if !spaceHeld { spaceHeld = true; NSCursor.openHand.set() }
        case 36, 76: // Return, Enter
            if selection.count == 1, let id = selection.first { beginEditing(id) }
        case 53: // Esc
            selection = []
        case 51, 117: // Löschtaste, Entf
            deleteSelection()
        case 123, 124, 125, 126:
            let dir: (Double, Double) = switch event.keyCode {
            case 123: (-1, 0)
            case 124: (1, 0)
            case 125: (0, 1)
            default: (0, -1)
            }
            if flags.contains(.option) && flags.contains(.command) {
                // ⌥⌘-Pfeil: Fläche um eine halbe Fensterbreite verschieben.
                var v = viewport
                v.pan(byViewDelta: -dir.0 * Double(bounds.width) / 2, -dir.1 * Double(bounds.height) / 2)
                setViewport(v, animated: true)
            } else if flags.contains(.option) && flags.contains(.shift) {
                resizeSelection(dw: dir.0 * 10, dh: dir.1 * 10)
            } else if flags.contains(.option) {
                interpretKeyEvents([event])  // ⌥-Pfeile: nächste Karte wählen (Phase 7, S-026)
            } else {
                let step = flags.contains(.shift) ? 10.0 : 1.0
                moveSelection(dx: dir.0 * step, dy: dir.1 * step)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceHeld = false
            if drag == nil { NSCursor.arrow.set() }
        } else {
            super.keyUp(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        spaceHeld = false
        return super.resignFirstResponder()
    }

    @objc func delete(_ sender: Any?) { deleteSelection() }

    override func cancelOperation(_ sender: Any?) { selection = [] }

    // MARK: Karten ändern (alle Wege laufen hier durch)

    /// S-008: neue Textkarte an einem Flächenpunkt, sofort im Modus Bearbeiten.
    @discardableResult
    func createTextCard(at point: CGPoint) -> Card? {
        guard let board, let context = board.modelContext else { return nil }
        let r = CardGeometry.newTextCardRect(at: point)
        let card = Card(kind: .text, x: r.minX, y: r.minY, width: r.width, height: r.height)
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        selection = [card.uid]
        model?.scheduleSave()
        beginEditing(card.uid)
        updateAccessibility()
        return card
    }

    /// ⇧⌘N und Symbolleiste: neue Textkarte in der Mitte des sichtbaren Bereichs.
    func createTextCardInCenter() {
        let c = viewport.canvasPoint(fromView: CGPoint(x: bounds.midX - 90, y: bounds.midY - 30), viewSize: bounds.size)
        createTextCard(at: c)
    }

    func setRect(of card: Card, to r: CGRect) {
        let size = CardGeometry.clampedSize(width: r.width, height: r.height)
        card.x = r.minX
        card.y = r.minY
        card.width = size.width
        card.height = size.height
        card.modifiedAt = .now
        refresh(card)
        model?.scheduleSave()
    }

    func moveSelection(dx: Double, dy: Double) {
        for id in selection { if let c = cards[id] { setRect(of: c, to: rect(of: c).offsetBy(dx: dx, dy: dy)) } }
    }

    func resizeSelection(dw: Double, dh: Double) {
        for id in selection {
            guard let c = cards[id] else { continue }
            // Erst begrenzen, dann CGRect bauen: CGRect macht aus negativer Breite eine positive.
            let size = CardGeometry.clampedSize(width: c.width + dw, height: c.height + dh)
            setRect(of: c, to: CGRect(origin: CGPoint(x: c.x, y: c.y), size: size))
        }
    }

    /// S-012: löscht die ausgewählten Karten. (Widerrufen kommt in Phase 7, S-022.)
    func deleteSelection() {
        guard let context = board?.modelContext, !selection.isEmpty else { return }
        let ids = selection
        for id in ids {
            if let card = cards[id] { context.delete(card) }
            removeLayer(id)
        }
        selection = []
        model?.scheduleSave()
        updateAccessibility()
    }

    func select(_ ids: Set<UUID>) { selection = ids.intersection(cards.keys) }

    private func selectionChanged(from old: Set<UUID>) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in old.subtracting(selection) { layers[id]?.isSelected = false }
        for id in selection.subtracting(old) { layers[id]?.isSelected = true }
        CATransaction.commit()
    }

    // MARK: Bearbeiten (S-009)

    func beginEditing(_ id: UUID) {
        guard let card = cards[id], card.kind == .text else { return }
        if editingID != nil { endEditing() }
        selection = [id]
        editingID = id
        layers[id]?.isEditing = true
        let editor = CardEditor(text: card.text) { [weak self] text in self?.textChanged(text) } onEnd: { [weak self] in
            self?.endEditing()
        }
        self.editor = editor
        addSubview(editor)
        layoutEditor()
        editor.focus()
    }

    func endEditing() {
        guard let id = editingID else { return }
        editingID = nil
        let editor = self.editor
        self.editor = nil
        editor?.removeFromSuperview()
        layers[id]?.isEditing = false
        if let card = cards[id] {
            if CardGeometry.isEmptyText(card.text) {
                // S-008: Eine leere Karte verschwindet beim Verlassen wieder.
                card.modelContext?.delete(card)
                removeLayer(id)
                updateAccessibility()
            } else {
                refresh(card)
            }
        }
        model?.scheduleSave()
        window?.makeFirstResponder(self)
    }

    /// Text übernehmen; wächst der Text über die Karte hinaus, wächst die Karte mit.
    private func textChanged(_ text: String) {
        guard let id = editingID, let card = cards[id] else { return }
        card.text = text
        card.modifiedAt = .now
        let needed = CardEditor.height(for: text, width: card.width) + 2 * CardLayer.textInset.height
        if needed > card.height { card.height = needed }
        refresh(card)
        layoutEditor()
        model?.scheduleSave()
    }

    private func layoutEditor() {
        guard let editor, let id = editingID, let card = cards[id] else { return }
        let r = viewport.viewRect(fromCanvas: rect(of: card), viewSize: bounds.size)
        editor.place(viewRect: r, canvasSize: CGSize(width: card.width, height: card.height))
    }

    // MARK: VoiceOver

    /// VoiceOver-Elemente werden erst gebaut, wenn VoiceOver danach fragt.
    private var accessibilityCache: [NSAccessibilityElement]?

    private func updateAccessibility() {
        accessibilityCache = nil
        if let board {
            setAccessibilityLabel("Board \(board.name), \(cards.count) Karten")
        } else {
            setAccessibilityLabel("Kein Board")
        }
    }

    override func accessibilityChildren() -> [Any]? {
        if let accessibilityCache { return accessibilityCache }
        let sorted = cards.values.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let elements: [NSAccessibilityElement] = sorted.map { card in
            let element = NSAccessibilityElement()
            let id = card.uid
            element.setAccessibilityCustomActions([
                NSAccessibilityCustomAction(name: "Bearbeiten") { [weak self] in
                    MainActor.assumeIsolated { self?.beginEditing(id) }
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
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityLabel("Textkarte: \(card.text)")
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(viewport.viewRect(fromCanvas: rect(of: card), viewSize: bounds.size))
            return element
        }
        accessibilityCache = elements
        return elements
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    // MARK: Für Selbsttest und Messung

    var cardCount: Int { cards.count }
    /// Karten im sichtbaren Bereich, deren Text nicht gezeichnet würde (muss 0 sein).
    var visibleCardsWithoutText: Int {
        let visible = viewport.visibleCanvasRect(viewSize: bounds.size)
        return cards.values.filter { visible.intersects(rect(of: $0)) && layers[$0.uid]?.isNearScreen != true }.count
    }
    func layerFrame(_ id: UUID) -> CGRect? { layers[id]?.frame }
    func viewPoint(ofCanvas p: CGPoint) -> CGPoint { viewport.viewPoint(fromCanvas: p, viewSize: bounds.size) }
}

/// SwiftUI-Hülle für die Fläche.
struct BoardCanvas: NSViewRepresentable {
    let board: Board
    @Environment(AppModel.self) private var model

    func makeNSView(context: Context) -> BoardCanvasView {
        let view = BoardCanvasView(frame: .zero)
        view.model = model
        model.canvas = view
        view.show(board)
        return view
    }

    func updateNSView(_ view: BoardCanvasView, context: Context) {
        model.canvas = view
        view.show(board)
    }
}
