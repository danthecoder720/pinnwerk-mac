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
    weak var model: AppModel? {
        didSet { model?.player.onChange = { [weak self] id in self?.mediaChanged(id) } }
    }
    private(set) var board: Board?
    private(set) var viewport = Viewport()

    let grid = DotGridLayer()
    /// S-058: Hintergrundbild des Boards, am Fenster fest (es wandert nicht mit der Fläche).
    let backgroundImageLayer = CALayer()
    /// Welches Bild gerade im Hintergrund liegt bzw. lädt.
    var backgroundImageFile = ""
    private let world = CALayer()
    var worldLayer: CALayer { world }
    var layers: [UUID: CardLayer] = [:]
    var cards: [UUID: Card] = [:]
    /// Pfeile zwischen Karten (S-041). Sie sind Karten der Art `.arrow`, liegen aber nicht in
    /// `cards`: Sie haben keine eigene Fläche und werden aus den Karten an ihren Enden berechnet.
    var arrows: [UUID: Card] = [:]
    var arrowLayers: [UUID: ArrowLayer] = [:]
    /// Vorschau beim Aufziehen eines Pfeils.
    let connectPreview = ArrowLayer(uid: UUID())
    /// Zeichnen (S-044): der Strich, solange man zieht, und seine Punkte auf der Fläche.
    let drawPreview = CAShapeLayer()
    var drawingPoints: [CGPoint]?
    /// Radieren (S-045): letzter Punkt und die Striche, über die der Radierer schon fuhr.
    var erasing: (last: CGPoint, hit: Set<UUID>)?
    var selection: Set<UUID> = [] { didSet { selectionChanged(from: oldValue) } }
    private(set) var editingID: UUID?
    private var editor: CardEditor?
    /// Offene Emoji-Auswahl eines Stickers (S-059).
    var stickerPopover: NSPopover?

    enum Drag {
        /// `copy`: ⌥ beim Ziehen gehalten, es entstehen Kopien (S-038).
        case move(ids: [UUID], start: CGPoint, original: [UUID: CGRect], before: [UUID: CardSnapshot?], moved: Bool, copy: Bool)
        case resize(id: UUID, original: CGRect, before: [UUID: CardSnapshot?])
        case pan(last: CGPoint)
        /// S-021: Auswahlrahmen von `start` (Flächenpunkt); `base` bleibt mit ⇧/⌘ ausgewählt.
        case marquee(start: CGPoint, base: Set<UUID>)
        /// S-041: Pfeil von Karte `from` aufziehen; `over` ist die Karte unter dem Zeiger.
        case connect(from: UUID, over: UUID?)
        /// S-068: Eintrag `index` in Spalte `lane` einer Kanban-Karte verschieben; `to` ist die Ablagestelle.
        case kanban(id: UUID, lane: Int, index: Int, original: KanbanBoard, to: KanbanTarget?)
    }
    /// Hilfslinien beim Ziehen (S-063): Versatz, um den die Karten einrasten, und die Linien.
    var snapOffset = CGSize.zero
    /// Der Selbsttest schaltet das Einrasten für Prüfungen mit genauen Positionen aus.
    var snapping = true
    let guideLayer = CAShapeLayer()
    /// Der Auswahlrahmen, halbtransparent in der Akzentfarbe.
    private let marqueeLayer = CAShapeLayer()
    /// Ziel beim Ziehen (Board-Karte, Spalte, Fach) und die Einfügelinie in Spalten.
    var dropTarget: DropTarget?
    let insertionLine = CAShapeLayer()
    /// Rückfrage vor dem Löschen von Boards mit Inhalt. Der Selbsttest ersetzt sie.
    var confirm: (_ title: String, _ message: String) -> Bool = { title, message in
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Löschen").hasDestructiveAction = true
        alert.addButton(withTitle: "Abbrechen").keyEquivalent = "\r"
        alert.buttons[0].keyEquivalent = ""
        return alert.runModal() == .alertFirstButtonReturn
    }
    /// Zustand der Karte vor dem Bearbeiten, für einen einzigen Widerrufen-Schritt (S-022).
    private var editBefore: [UUID: CardSnapshot?]?
    /// Karten der Spalte vor dem Bearbeiten einer Karte darin.
    private var columnBefore: [UUID: CardSnapshot?]?
    /// Name des Boards vor dem Umbenennen über seine Karte.
    private var boardNameBefore: String?
    var drag: Drag?
    private var spaceHeld = false
    /// Öffnet Links im Standardbrowser. Der Selbsttest ersetzt das, damit kein Browser aufgeht.
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Linkvorschau (S-047): Karten, deren Vorschau gerade lädt, und wer sie holt. In Testläufen
    /// (APP_STORE gesetzt) gibt es kein Netzwerk; der Selbsttest setzt eine eigene Quelle.
    var loadingPreviews: Set<UUID> = []
    /// Phase 11: Aufgaben, solange eine Liste bearbeitet wird; ein noch nicht eingetragener
    /// Schritt aus dem Informationsbereich; die Pipette (der Selbsttest ersetzt sie).
    var editingTasks: [TaskItem]?
    var pendingChange: (id: UUID, name: String, before: [UUID: CardSnapshot?])?
    lazy var changeCommitter = Debouncer(delay: .milliseconds(500)) { [weak self] in self?.commitPendingChange() }
    var colorSampler: (@escaping @MainActor (SwatchColor?) -> Void) -> Void = { systemColorSampler($0) }
    var previewFetcher: @MainActor (URL) async -> LinkPreview? = { url in
        Store.isOverridden ? nil : await LinkPreviewService.fetch(url)
    }
    private var loader: ImageLoader? {
        if _loader == nil, let store = model?.images { _loader = ImageLoader(store: store) }
        return _loader
    }
    private var _loader: ImageLoader?
    /// Rahmen beim Darüberziehen von Bildern und Links (S-015).
    let dropHighlight = CAShapeLayer()
    private lazy var settle = Debouncer(delay: .milliseconds(180)) { [weak self] in self?.viewportSettled() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Karten enden am Rand der Fläche und scheinen nicht unter Seitenleiste und Informationsbereich durch.
        layer?.masksToBounds = true
        layerContentsRedrawPolicy = .never
        world.anchorPoint = .zero
        world.actions = ["transform": NSNull(), "sublayers": NSNull()]
        backgroundImageLayer.anchorPoint = .zero
        backgroundImageLayer.contentsGravity = .resizeAspectFill
        backgroundImageLayer.masksToBounds = true
        backgroundImageLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        backgroundImageLayer.isHidden = true
        layer?.addSublayer(backgroundImageLayer)
        layer?.addSublayer(grid)
        layer?.addSublayer(world)
        dropHighlight.fillColor = nil
        dropHighlight.lineWidth = 3
        dropHighlight.isHidden = true
        dropHighlight.actions = ["hidden": NSNull(), "path": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(dropHighlight)
        marqueeLayer.lineWidth = 1
        marqueeLayer.isHidden = true
        marqueeLayer.zPosition = 1_000_000
        marqueeLayer.actions = ["hidden": NSNull(), "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(marqueeLayer)
        guideLayer.lineWidth = 1
        guideLayer.fillColor = nil
        guideLayer.isHidden = true
        guideLayer.zPosition = 1_000_001
        guideLayer.actions = ["hidden": NSNull(), "path": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(guideLayer)
        insertionLine.lineWidth = 3
        insertionLine.lineCap = .round
        insertionLine.isHidden = true
        insertionLine.zPosition = 1_000_001
        insertionLine.actions = ["hidden": NSNull(), "path": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(insertionLine)
        connectPreview.isHidden = true
        world.addSublayer(connectPreview)
        drawPreview.isHidden = true
        drawPreview.fillColor = nil
        drawPreview.lineCap = .round
        drawPreview.lineJoin = .round
        drawPreview.zPosition = 999_000
        drawPreview.actions = ["path": NSNull(), "strokeColor": NSNull(), "hidden": NSNull(), "lineWidth": NSNull()]
        world.addSublayer(drawPreview)
        registerForDraggedTypes([.fileURL, .URL, .png, .tiff, .string, Self.jpegType, Self.heicType])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    // MARK: Board laden

    /// Zeigt `board`. Speichert vorher den Ausschnitt des bisherigen Boards (S-007).
    func show(_ board: Board?) {
        // Gleiches Objekt: nichts zu tun. Nach „Ersetzen“ beim Import kann ein neues Board
        // dieselbe uid haben wie das alte, darum zählt hier das Objekt, nicht die uid.
        guard board !== self.board else { return }
        endEditing()
        storeViewport()
        self.board = board
        selection = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.values.forEach { $0.removeFromSuperlayer() }
        arrowLayers.values.forEach { $0.removeFromSuperlayer() }
        layers = [:]
        cards = [:]
        arrows = [:]
        arrowLayers = [:]
        culledAt = nil
        if model?.arrowMode == true { setArrowMode(false) }
        if model?.drawMode == true { setDrawMode(false) }
        applyBackground()
        if let board {
            viewport = Viewport(centerX: board.viewportX, centerY: board.viewportY, zoom: board.zoom)
            // Gelöschte Karten bleiben bis zum Speichern in der Liste des Boards; sie gehören nicht auf die Fläche.
            let live = board.cards.filter { !$0.isDeleted && $0.modelContext != nil && !$0.inInbox }
            for card in live.sorted(by: { $0.zIndex < $1.zIndex }) where card.kind != .arrow { addLayer(for: card) }
            refreshColumns()
            syncArrows(live.filter { $0.kind == .arrow })
        }
        applyViewport(settled: true)
        cullIfNeeded(force: true)
        CATransaction.commit()
        updateAccessibility()
        if model?.pendingReveal != nil { DispatchQueue.main.async { [weak self] in self?.applyPendingReveal() } }
    }

    /// Die Karte aus `model.pendingReveal` auswählen und in den sichtbaren Bereich holen.
    func applyPendingReveal() {
        guard let id = model?.pendingReveal, cards[id] != nil else { return }
        model?.pendingReveal = nil
        selection = [id]
        reveal([id])
    }

    /// Lädt die Karten neu, wenn sich das Datenmodell von außen geändert hat.
    func reloadCards() {
        guard let board else { return }
        let all = board.cards.filter { !$0.isDeleted && $0.modelContext != nil && !$0.inInbox }
        let live = all.filter { $0.kind != .arrow }
        let current = Set(live.map(\.uid))
        for id in layers.keys where !current.contains(id) { removeLayer(id) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for card in live.sorted(by: { $0.zIndex < $1.zIndex }) {
            if layers[card.uid] == nil { addLayer(for: card) } else { refresh(card) }
        }
        refreshColumns()
        syncArrows(all.filter { $0.kind == .arrow })
        CATransaction.commit()
        updateImages()
        updateAccessibility()
    }

    func addLayer(for card: Card) {
        let layer = CardLayer(uid: card.uid)
        layer.apply(appearance: effectiveAppearance, highContrast: highContrast)
        layer.setZoom(viewport.zoom, backingScale: backingScale)
        layer.zPosition = CGFloat(card.zIndex)
        layer.imageFile = card.imageFile
        layer.isLocked = card.locked
        layer.tint = tint(of: card)
        layer.font = CardFont.named(card.font)
        layer.setContent(content(of: card))
        layer.update(frame: rect(of: card))
        if let culledAt, bounds.width > 0 {
            let visible = culledAt.visibleCanvasRect(viewSize: bounds.size)
            layer.isNearScreen = visible.insetBy(dx: -visible.width, dy: -visible.height).intersects(rect(of: card))
        }
        world.addSublayer(layer)
        layers[card.uid] = layer
        cards[card.uid] = card
        layer.canResize = canResize(card)
        layoutArrows(touching: [card.uid])
    }

    /// Spalten zeigen „Karten hierher ziehen“, solange sie leer sind; das hängt von den
    /// anderen Karten ab, darum nach dem Laden noch einmal.
    func refreshColumns() {
        for card in cards.values where card.kind == .column { refresh(card) }
    }

    func refreshLayer(_ card: Card) { refresh(card) }
    func removeCardLayer(_ id: UUID) { removeLayer(id) }
    func setEditBefore(_ state: [UUID: CardSnapshot?]) { editBefore = state }
    /// Weitere Karten, die zum selben Schritt wie das Bearbeiten gehören (Mindmap: Pfeil und verschobene Karten).
    func setEditExtra(_ state: [UUID: CardSnapshot?]) { columnBefore = state }

    private func removeLayer(_ id: UUID) {
        layers[id]?.removeFromSuperlayer()
        layers[id] = nil
        cards[id] = nil
        selection.remove(id)
        model?.player.cardRemoved(id)
        layoutArrows(touching: [id])
    }

    private func refresh(_ card: Card) {
        guard let layer = layers[card.uid] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = CGFloat(card.zIndex)
        layer.isLocked = card.locked
        layer.canResize = canResize(card)
        layer.tint = tint(of: card)
        layer.font = CardFont.named(card.font)
        if layer.imageFile != card.imageFile {
            layer.imageFile = card.imageFile
            layer.setImage(nil, step: 0)
        }
        let wasMissing = layer.content == .image(missing: true)
        layer.setContent(wasMissing ? layer.content : content(of: card))
        layer.update(frame: rect(of: card))
        layoutArrows(touching: [card.uid])
        CATransaction.commit()
        if card.kind == .image || layer.content.wantsImage { updateImages() }
    }

    /// Was eine Karte zeigt. Ob ein Bild fehlt, stellt erst das Laden fest.
    private func content(of card: Card) -> CardContent {
        switch card.kind {
        case .text: .text(card.text)
        case .link: linkContent(of: card)
        case .audio: mediaContent(of: card) ?? .text(card.text)
        case .tasks: tasksContent(of: card)
        case .swatch: swatchContent(of: card)
        case .image: .image(missing: card.imageFile.isEmpty)
        case .board:
            target(of: card).map { .board(name: $0.name, count: BoardTree.cardCount(of: $0), symbol: BoardSymbol.resolved($0.symbol)) }
                ?? .shortcut(name: "", missing: true, color: nil)
        case .shortcut:
            target(of: card).map { .shortcut(name: $0.name, missing: false, color: CardColor.forBoard(raw: $0.color, id: $0.uid)) }
                ?? .shortcut(name: "", missing: true, color: nil)
        case .column:
            .column(title: card.text, empty: !cards.values.contains { $0.columnUID == card.uid })
        case .arrow:
            .text("")
        case .stroke:
            .stroke(pen: Pen.named(card.pen), color: CardColor.named(card.color), points: StrokeGeometry.decode(card.ink))
        case .sticker:
            .sticker(StickerSet.clean(card.text))
        case .shape:
            .shape(ShapeKind.named(card.shape), text: card.text)
        case .frame:
            .frame(title: card.text)
        case .table:
            .table(TableData.parse(card.text))
        case .timeline:
            .timeline(Timeline.parse(card.text))
        case .kanban:
            .kanban(KanbanBoard.parse(card.text))
        }
    }

    /// Farbe der Karte: eigene Farbe, bei Board-Karten die des Boards (S-043).
    private func tint(of card: Card) -> CardColor? {
        switch card.kind {
        case .text, .link, .column, .audio, .tasks, .shape, .frame, .table, .timeline, .kanban: CardColor.named(card.color)
        case .board: target(of: card).map { CardColor.forBoard(raw: $0.color, id: $0.uid) }
        case .image, .shortcut, .arrow, .stroke, .swatch, .sticker: nil
        }
    }

    /// Bildkarten in Sichtweite bekommen ihr Bild in passender Auflösung, alle anderen geben
    /// es frei (S-017). Läuft nach dem Abgleich der Sichtweite und wenn der Zoom zur Ruhe kommt.
    private func updateImages() {
        guard let loader else { return }
        let scale = Double(backingScale)
        for (id, layer) in layers {
            guard layer.content.wantsImage, let card = cards[id] else { continue }
            if layer.isNearScreen {
                let size: CGSize = switch layer.content {
                case .media: MediaCardLayout(size: rect(of: card).size).cover.size
                case .linkPreview: CGSize(width: card.width, height: max(1, card.height - CardGeometry.linkPreviewTextHeight))
                default: rect(of: card).size
                }
                let step = ImageStore.pixelStep(cardSize: size, zoom: viewport.zoom, backingScale: scale)
                guard layer.loadedStep < step, layer.requestedStep < step else { continue }
                layer.requestedStep = step
                let file = card.imageFile
                loader.load(file, step: step) { [weak self, weak layer] image in
                    guard let self, let layer, layer.imageFile == file, layer.requestedStep == step else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    if let image {
                        if layer.isNearScreen { layer.setImage(image, step: step) } else { layer.requestedStep = 0 }
                    } else if !loader.store.exists(file) {
                        layer.setContent(layer.content.withoutImage)
                        self.accessibilityCache = nil
                    } else {
                        layer.requestedStep = 0
                    }
                    CATransaction.commit()
                }
            } else if layer.loadedStep > 0 || layer.requestedStep > 0 {
                layer.setImage(nil, step: 0)
            }
        }
    }

    func rect(of card: Card) -> CGRect {
        CGRect(x: card.x, y: card.y, width: card.width, height: card.height)
    }

    var items: [CardGeometry.Item] {
        cards.values.map { CardGeometry.Item(id: $0.uid, rect: rect(of: $0), z: $0.zIndex) }
    }

    var backingScale: CGFloat { window?.backingScaleFactor ?? 2 }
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
        backgroundImageLayer.frame = bounds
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
        updateImages()
    }

    /// Nach dem Verschieben oder Zoomen: Text scharf rastern, Ränder anpassen, Ausschnitt merken.
    private func viewportSettled() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = backingScale
        for layer in layers.values { layer.setZoom(viewport.zoom, backingScale: scale) }
        CATransaction.commit()
        updateImages()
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
            // Phase 10: leicht warme Fläche statt Fensterweiß, damit Karten und Zettel leuchten.
            // S-058: oder die Farbe des Boards.
            layer?.backgroundColor = CardPalette.boardBackground(CardColor.named(board?.backgroundColor ?? "")).cgColor
            backgroundImageLayer.opacity = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.7 : 1
            let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            grid.dotColor = (highContrast ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor)
                .withAlphaComponent(highContrast ? 0.8 : 0.5).cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers.values { layer.apply(appearance: effectiveAppearance, highContrast: highContrast) }
        for layer in arrowLayers.values { layer.apply(appearance: effectiveAppearance) }
        connectPreview.apply(appearance: effectiveAppearance)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        viewDidChangeEffectiveAppearance()
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            keyObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateSelectionActive() }
            })
        }
        // Ein noch offener Schritt aus dem Informationsbereich wird vor ⌘Z eingetragen.
        for name in [NSNotification.Name.NSUndoManagerWillUndoChange, NSNotification.Name.NSUndoManagerWillRedoChange] {
            keyObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.commitPendingChange() }
            })
        }
        updateSelectionActive()
    }
    private var keyObservers: [any NSObjectProtocol] = []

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

    /// Zeigerstelle wie SwiftUI sie im Fenster misst (oben links), für das Fach „Unsortiert“.
    func swiftUIPoint(_ event: NSEvent) -> CGPoint {
        let w = event.locationInWindow
        return CGPoint(x: w.x, y: (window?.contentView?.bounds.height ?? 0) - w.y)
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
        // S-044: Mit dem Werkzeug „Stift“ zeichnet man überall, auch über Karten.
        if model?.drawMode == true {
            beginDraw(at: p)
            return
        }
        let hit = topmost(at: p)
        // S-041: Mit dem Werkzeug „Pfeil“ zieht man von Karte zu Karte; Klick ins Leere beendet es.
        if model?.arrowMode == true {
            if let hit = topmost(at: p, strokes: false) {
                selection = []
                drag = .connect(from: hit, over: nil)
                showConnectPreview(from: hit, to: p, over: nil)
            } else {
                setArrowMode(false)
            }
            return
        }
        // S-020: ⌘-Klick auf eine Linkkarte öffnet den Link, ein einfacher Klick wählt nur aus.
        if event.modifierFlags.contains(.command), let hit, cards[hit]?.kind == .link {
            selection = [hit]
            openLink(hit)
            return
        }
        // S-048, S-049: Knopf ▶︎/⏸ und Fortschrittsbalken; S-050: Kreis einer Aufgabe.
        if let hit, !event.modifierFlags.contains(.shift),
           handleMediaClick(on: hit, at: p, clickCount: event.clickCount) || handleTaskClick(on: hit, at: p, clickCount: event.clickCount) {
            return
        }
        if event.clickCount == 2 {
            if let hit { openOrEdit(hit) } else { createTextCard(at: p) }
            return
        }
        // S-068: Einträge einer Kanban-Karte zieht man in eine andere Spalte.
        if let hit, !event.modifierFlags.contains(.shift), !event.modifierFlags.contains(.command), beginKanbanDrag(on: hit, at: p) {
            return
        }
        let adding = event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command)
        if hit == nil, let arrow = arrowHit(at: p) {
            // S-042: Klick auf einen Pfeil wählt ihn aus.
            if adding {
                if selection.contains(arrow) { selection.remove(arrow) } else { selection.insert(arrow) }
            } else {
                selection = [arrow]
            }
            return
        }
        guard let hit else {
            // S-021: Ziehen auf freier Fläche zieht einen Auswahlrahmen auf.
            let base = adding ? selection : []
            selection = base
            drag = .marquee(start: p, base: base)
            return
        }
        if selection.count == 1, selection.contains(hit), let card = cards[hit], canResize(card),
           CardGeometry.isOnHandle(p, of: rect(of: card), zoom: viewport.zoom) {
            drag = .resize(id: hit, original: rect(of: card), before: card.kind == .column ? trackAll() : snapshot([hit]))
            return
        }
        if adding {
            if selection.contains(hit) { selection.remove(hit) } else { selection.insert(hit) }
            if !selection.contains(hit) { return }
        } else if !selection.contains(hit) {
            selection = [hit]
        }
        // Eine Spalte nimmt ihre Karten mit; fixierte Karten bleiben liegen (S-035, S-037).
        let ids = dragIDs(for: selection)
        guard !ids.isEmpty else { return }
        var original: [UUID: CGRect] = [:]
        for id in ids { if let c = cards[id] { original[id] = rect(of: c) } }
        drag = .move(ids: ids, start: p, original: original, before: trackAll(), moved: false,
                     copy: event.modifierFlags.contains(.option))
    }

    override func mouseDragged(with event: NSEvent) {
        if isDrawing {
            continueDraw(to: canvasPoint(event))
            return
        }
        guard let drag else { return }
        switch drag {
        case .pan(let last):
            let now = convert(event.locationInWindow, from: nil)
            var v = viewport
            v.pan(byViewDelta: Double(now.x - last.x), Double(now.y - last.y))
            setViewport(v)
            self.drag = .pan(last: now)
        case .marquee(let start, let base):
            let p = canvasPoint(event)
            let r = CGRect(x: start.x, y: start.y, width: p.x - start.x, height: p.y - start.y).standardized
            // Rahmen nur, wenn sie ganz im Auswahlrahmen liegen; sonst wählt man beim Aufziehen darin immer den Rahmen mit.
            selection = base.union(CardGeometry.touching(r, in: items).filter { id in
                guard let card = cards[id], card.kind == .frame else { return true }
                return r.contains(rect(of: card))
            })
            showMarquee(viewport.viewRect(fromCanvas: r, viewSize: bounds.size))
        case .move(let ids, let start, let original, let before, let moved, let copy):
            let p = canvasPoint(event)
            // S-063: an Kanten und Mitten anderer Karten einrasten; ⌘ gedrückt halten schaltet das aus.
            let snap = snapMove(ids: ids, original: original, dx: p.x - start.x, dy: p.y - start.y,
                                enabled: !event.modifierFlags.contains(.command))
            let dx = p.x - start.x + snap.width, dy = p.y - start.y + snap.height
            if !moved, !copy {
                // S-010: Eine gezogene Karte kommt nach vorne.
                var z = CardGeometry.frontZ(items)
                for id in ids.filter({ cards[$0]?.kind != .frame }).sorted(by: { (cards[$0]?.zIndex ?? 0) < (cards[$1]?.zIndex ?? 0) }) {
                    cards[id]?.zIndex = z
                    layers[id]?.zPosition = CGFloat(z)
                    z += 1
                }
                NSCursor.closedHand.push()
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for id in ids {
                guard let r = original[id] else { continue }
                layers[id]?.update(frame: r.offsetBy(dx: dx, dy: dy))
            }
            if !copy { layoutArrows(touching: Set(ids)) }
            CATransaction.commit()
            if !copy { updateDropTarget(at: p, viewPoint: swiftUIPoint(event), moving: ids) }
            self.drag = .move(ids: ids, start: start, original: original, before: before, moved: true, copy: copy)
        case .resize(let id, let original, _):
            guard let card = cards[id] else { return }
            let r = resized(card, original, to: canvasPoint(event))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layers[id]?.update(frame: r)
            layoutArrows(touching: [id])
            CATransaction.commit()
        case .connect(let from, _):
            let p = canvasPoint(event)
            let over = topmost(at: p, strokes: false).flatMap { $0 == from ? nil : $0 }
            showConnectPreview(from: from, to: p, over: over)
            self.drag = .connect(from: from, over: over)
        case .kanban(let id, let lane, let index, let original, _):
            self.drag = .kanban(id: id, lane: lane, index: index, original: original,
                                to: continueKanbanDrag(id, lane: lane, index: index, original: original, at: canvasPoint(event)))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDrawing {
            endDraw()
            return
        }
        defer { drag = nil }
        guard let drag else { return }
        switch drag {
        case .pan:
            if spaceHeld { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
        case .marquee:
            showMarquee(nil)
            if selection.count > 1 { announce("\(selection.count) Karten ausgewählt") }
        case .move(let ids, let start, let original, let before, let moved, let copy):
            guard moved else { return }
            NSCursor.pop()
            let p = canvasPoint(event)
            let snap = snapOffset
            showGuides([])
            snapOffset = .zero
            finishMove(ids: ids, original: original, dx: p.x - start.x + snap.width, dy: p.y - start.y + snap.height, before: before, copy: copy)
        case .resize(let id, let original, let before):
            guard let card = cards[id] else { return }
            setRect(of: card, to: resized(card, original, to: canvasPoint(event)))
            if card.kind == .column {
                relayoutColumn(id)
                registerDiff("Größe ändern", before: before)
            } else {
                registerStep("Größe ändern", before: before, after: snapshot([id]))
            }
        case .connect(let from, let over):
            hideConnectPreview()
            if let over {
                createArrow(from: from, to: over)
            } else {
                model?.showNotice("Lass den Pfeil auf einer anderen Karte los.")
            }
        case .kanban(let id, let lane, let index, let original, let to):
            finishKanbanDrag(id, lane: lane, index: index, original: original, to: to)
        }
    }

    private func showMarquee(_ rect: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let rect {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                marqueeLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
                marqueeLayer.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
            }
            marqueeLayer.frame = bounds
            marqueeLayer.path = CGPath(rect: rect.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        }
        marqueeLayer.isHidden = rect == nil
        CATransaction.commit()
    }

    /// Bildkarten behalten beim Ändern der Größe ihr Seitenverhältnis.
    /// Spalten ändern nur ihre Breite; die Höhe ergibt sich aus ihren Karten.
    private func resized(_ card: Card, _ original: CGRect, to point: CGPoint) -> CGRect {
        switch card.kind {
        case .image: CardGeometry.resizedKeepingAspect(original, bottomRight: point)
        case .tasks:
            CGRect(x: original.minX, y: original.minY, width: max(160, point.x - original.minX), height: original.height)
        case _ where card.isPlayable:
            // Audio- und Spotify-Karten: nur breiter oder schmaler, die Höhe bleibt.
            CGRect(x: original.minX, y: original.minY, width: max(200, point.x - original.minX), height: original.height)
        case .column: CGRect(x: original.minX, y: original.minY,
                             width: max(ColumnLayout.minWidth, point.x - original.minX), height: original.height)
        case .table, .kanban:
            // Tabelle und Kanban: Die Höhe ergibt sich aus dem Inhalt.
            CGRect(x: original.minX, y: original.minY, width: max(structuredMinWidth(card), point.x - original.minX), height: original.height)
        case .frame:
            CGRect(x: original.minX, y: original.minY, width: max(FrameGeometry.minSize.width, point.x - original.minX),
                   height: max(FrameGeometry.minSize.height, point.y - original.minY))
        case .timeline:
            CGRect(x: original.minX, y: original.minY, width: max(240, point.x - original.minX), height: max(120, point.y - original.minY))
        default: CardGeometry.resized(original, bottomRight: point)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = canvasPoint(event)
        if model?.drawMode == true { return }
        if let hit = topmost(at: p) {
            if !selection.contains(hit) { selection = [hit] }
        } else if let arrow = arrowHit(at: p), !selection.contains(arrow) {
            selection = [arrow]
        }
        super.rightMouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = canvasPoint(event)
        let menu = NSMenu()
        if model?.drawMode == true { return nil }
        if let hit = topmost(at: p), let card = cards[hit] {
            switch card.kind {
            case .frame:
                menu.addItem(withTitle: "Titel bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
            case .table, .timeline, .kanban:
                menu.addItem(withTitle: "Bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
            case .text, .shape:
                menu.addItem(withTitle: "Bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                if card.kind == .shape { menu.addItem(withTitle: "Form", action: nil, keyEquivalent: "").submenu = shapeMenu(current: card) }
            case .sticker:
                menu.addItem(withTitle: "Emoji ändern …", action: #selector(stickerMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
            case .link:
                if card.spotifyURI != nil {
                    addPlayItem(to: menu, hit)
                    menu.addItem(withTitle: "In Spotify öffnen", action: #selector(openSpotifyMenu(_:)), keyEquivalent: "")
                        .representedObject = hit
                }
                menu.addItem(withTitle: "Im Browser öffnen", action: #selector(openLinkMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                menu.addItem(withTitle: "Titel bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                menu.addItem(withTitle: "Adresse bearbeiten …", action: #selector(editAddressMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                if let scheme = URL(string: card.linkURL)?.scheme, scheme == "https" || scheme == "http" {
                    menu.addItem(withTitle: "Vorschau neu laden", action: #selector(reloadPreviewMenu(_:)), keyEquivalent: "")
                        .representedObject = hit
                }
            case .tasks:
                menu.addItem(withTitle: "Bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
            case .swatch:
                menu.addItem(withTitle: "Titel bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                menu.addItem(withTitle: "Farbe aufnehmen", action: #selector(sampleColorMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                menu.addItem(withTitle: "Farbwert kopieren", action: #selector(copySwatchMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                let formats = NSMenu()
                for format in SwatchFormat.allCases {
                    let item = formats.addItem(withTitle: format.title, action: #selector(swatchFormatMenu(_:)), keyEquivalent: "")
                    item.representedObject = [hit.uuidString, format.rawValue]
                    item.state = SwatchFormat.named(card.swatchFormat) == format ? .on : .off
                    item.target = self
                }
                menu.addItem(withTitle: "Farbformat", action: nil, keyEquivalent: "").submenu = formats
            case .audio:
                addPlayItem(to: menu, hit)
                menu.addItem(withTitle: "Titel bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "")
                    .representedObject = hit
                let reveal = menu.addItem(withTitle: "Im Finder zeigen", action: #selector(revealAudioMenu(_:)), keyEquivalent: "")
                reveal.representedObject = hit
                menu.autoenablesItems = false
                reveal.isEnabled = model?.audio.exists(card.mediaFile) ?? false
            case .image:
                // S-017: Fehlt die Datei, ist „Im Finder zeigen“ ausgegraut.
                let item = menu.addItem(withTitle: "Im Finder zeigen", action: #selector(revealImageMenu(_:)), keyEquivalent: "")
                item.representedObject = hit
                menu.autoenablesItems = false
                item.isEnabled = model?.images.exists(card.imageFile) ?? false
            case .board:
                menu.addItem(withTitle: "Öffnen", action: #selector(openBoardMenu(_:)), keyEquivalent: "").representedObject = hit
                menu.addItem(withTitle: "Umbenennen", action: #selector(editSelectedMenu(_:)), keyEquivalent: "").representedObject = hit
                menu.addItem(withTitle: "Verknüpfung erstellen", action: #selector(shortcutMenu(_:)), keyEquivalent: "").representedObject = hit
            case .shortcut:
                let open = menu.addItem(withTitle: "Öffnen", action: #selector(openBoardMenu(_:)), keyEquivalent: "")
                open.representedObject = hit
                menu.autoenablesItems = false
                open.isEnabled = target(of: card) != nil
            case .column:
                menu.addItem(withTitle: "Titel bearbeiten", action: #selector(editSelectedMenu(_:)), keyEquivalent: "").representedObject = hit
            case .arrow, .stroke:
                break
            }
            if CardFont.applies(to: card.kind) {
                menu.addItem(withTitle: "Schrift", action: nil, keyEquivalent: "").submenu = fontMenu()
            }
            addCreativeItems(to: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: "Ausschneiden", action: #selector(cut(_:)), keyEquivalent: "")
            menu.addItem(withTitle: "Kopieren", action: #selector(copy(_:)), keyEquivalent: "")
            menu.addItem(withTitle: "Duplizieren", action: #selector(duplicate(_:)), keyEquivalent: "")
            addOrganizeItems(to: menu)
            menu.addItem(.separator())
            let delete = menu.addItem(withTitle: "Löschen", action: #selector(delete(_:)), keyEquivalent: "")
            menu.autoenablesItems = false
            delete.isEnabled = selection.contains { cards[$0]?.locked == false }
        } else if let arrow = arrowHit(at: p), arrows[arrow] != nil {
            addArrowItems(to: menu)
        } else {
            let value = NSValue(point: p)
            // „Neu“ an der Klickstelle: alle Werkzeuge der Werkzeugleiste.
            let new = NSMenu()
            for tool in Tool.allCases {
                if tool == .arrow || tool == .pen { continue }
                let title = switch tool {
                case .text: "Textkarte"
                case .note: "Notizzettel"
                case .arrow: "Pfeil"
                case .pen: "Stift"
                case .board: "Board"
                case .column: "Spalte"
                case .link: "Link …"
                case .image: "Bild …"
                case .audio: "Audio …"
                case .tasks: "Aufgabenliste"
                case .swatch: "Farbkarte"
                case .shape: "Form"
                case .sticker: "Sticker"
                }
                let item = new.addItem(withTitle: title, action: #selector(newToolHere(_:)), keyEquivalent: "")
                item.representedObject = [tool.rawValue, value] as [Any]
                item.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil)
                item.target = self
            }
            menu.addItem(withTitle: "Neu", action: nil, keyEquivalent: "").submenu = new
            let paste = menu.addItem(withTitle: "Einsetzen", action: #selector(pasteHere(_:)), keyEquivalent: "")
            paste.representedObject = value
            menu.autoenablesItems = false
            paste.isEnabled = canInsert(from: .general)
            menu.addItem(.separator())
            let all = menu.addItem(withTitle: "Alles auswählen", action: #selector(selectAll(_:)), keyEquivalent: "")
            all.isEnabled = !cards.isEmpty
            menu.addItem(withTitle: "Alles zeigen", action: #selector(zoomToFitMenu(_:)), keyEquivalent: "")
        }
        for item in menu.items { item.target = self }
        return menu
    }

    private func addPlayItem(to menu: NSMenu, _ id: UUID) {
        let playing = model?.player.playingCard == id
        menu.addItem(withTitle: playing ? "Anhalten" : "Abspielen", action: #selector(playMenu(_:)), keyEquivalent: "")
            .representedObject = id
    }

    @objc private func sampleColorMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { sampleColor(for: id) }
    }

    @objc private func copySwatchMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { copySwatchValue(id) }
    }

    @objc private func swatchFormatMenu(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2, let id = UUID(uuidString: pair[0]) else { return }
        setSwatchFormat(id, SwatchFormat.named(pair[1]))
    }

    @objc private func playMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { toggleMedia(id) }
    }

    @objc private func openSpotifyMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { openInSpotify(id) }
    }

    @objc private func reloadPreviewMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { loadPreview(id, manual: true) }
    }

    @objc private func revealAudioMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { revealAudio(id) }
    }

    @objc private func openLinkMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { openLink(id) }
    }

    @objc private func editAddressMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { editLinkAddress(id) }
    }

    @objc private func revealImageMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { revealImage(id) }
    }

    @objc private func newLinkHere(_ sender: NSMenuItem) {
        model?.linkSheet = LinkSheetRequest(point: (sender.representedObject as? NSValue)?.pointValue)
    }

    @objc private func addImageHere(_ sender: NSMenuItem) {
        chooseImages(at: (sender.representedObject as? NSValue)?.pointValue)
    }

    @objc private func pasteHere(_ sender: NSMenuItem) {
        guard let p = (sender.representedObject as? NSValue)?.pointValue else { return }
        Task { _ = await insertContents(of: .general, at: p) }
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
            if let id = selectedPlayable { toggleMedia(id) } else if selection.count == 1, let id = selection.first { beginEditing(id) }
        case 53: // Esc
            if isDrawing { cancelDrawing() } else if model?.drawMode == true { setDrawMode(false) } else if model?.arrowMode == true { setArrowMode(false) } else { selection = [] }
        case 48: // Tab: zur Seitenleiste und zurück (S-026)
            if flags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        case 51, 117: // Löschtaste, Entf
            deleteSelection()
        case 123, 124, 125, 126:
            let dir: (Double, Double) = switch event.keyCode {
            case 123: (-1, 0)
            case 124: (1, 0)
            case 125: (0, 1)
            default: (0, -1)
            }
            let vertical = event.keyCode == 125 || event.keyCode == 126
            if flags.contains(.command) && !flags.contains(.option) && !flags.contains(.shift) {
                // ⌘↑: übergeordnetes Board, ⌘↓: ausgewähltes Board öffnen (S-032).
                if event.keyCode == 126 {
                    model?.openParent()
                } else if event.keyCode == 125, selection.count == 1, let id = selection.first,
                          [.board, .shortcut].contains(cards[id]?.kind) {
                    openBoard(id)
                }
            } else if vertical && flags.contains(.option) && flags.contains(.command) && !selection.isEmpty {
                // S-037: ⌥⌘↑ nach vorne, ⌥⌘↓ nach hinten, mit ⇧ ganz.
                let up = event.keyCode == 126
                arrange(flags.contains(.shift) ? (up ? .front : .back) : (up ? .forward : .backward))
            } else if flags.contains(.option) && flags.contains(.command) {
                // ⌥⌘-Pfeil: Fläche um eine halbe Fensterbreite verschieben.
                var v = viewport
                v.pan(byViewDelta: -dir.0 * Double(bounds.width) / 2, -dir.1 * Double(bounds.height) / 2)
                setViewport(v, animated: true)
            } else if flags.contains(.option) && flags.contains(.shift) {
                resizeSelection(dw: dir.0 * 10, dh: dir.1 * 10)
            } else if flags.contains(.option) {
                // S-026: ⌥-Pfeile wählen die nächste Karte in dieser Richtung.
                let direction: CardGeometry.Direction = switch event.keyCode {
                case 123: .left
                case 124: .right
                case 125: .down
                default: .up
                }
                selectNearest(direction)
            } else {
                let step = flags.contains(.shift) ? 10.0 : 1.0
                moveSelection(dx: dir.0 * step, dy: dir.1 * step)
            }
        default:
            // S-044: Im Zeichenmodus wechseln 1 bis 4 den Stift.
            if model?.drawMode == true, flags.isEmpty,
               let tool = DrawTool.allCases.first(where: { $0.key == event.charactersIgnoringModifiers }) {
                chooseDrawTool(tool)
                return
            }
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
        let ok = super.resignFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.updateSelectionActive() } }
        return ok
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        // S-026: Mit Tab auf die Fläche gekommen und nichts ausgewählt: erste Karte in Leserichtung.
        if ok, selection.isEmpty, let event = NSApp.currentEvent, event.type == .keyDown, event.keyCode == 48,
           let first = CardGeometry.readingOrder(items).first {
            selection = [first]
            reveal([first])
        }
        if ok { DispatchQueue.main.async { [weak self] in self?.updateSelectionActive() } }
        return ok
    }

    @objc func delete(_ sender: Any?) { deleteSelection() }

    override func cancelOperation(_ sender: Any?) {
        if isDrawing { cancelDrawing() } else if model?.drawMode == true { setDrawMode(false) } else if model?.arrowMode == true { setArrowMode(false) } else { selection = [] }
    }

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
        // Anlegen und erstes Tippen sind zusammen ein Schritt „Neue Textkarte“.
        editBefore = absent([card.uid])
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
        // Fixierte Karten bleiben liegen, Karten in Spalten bleiben in ihrer Spalte.
        let ids = Set(dragIDs(for: selection).filter { id in
            guard let card = cards[id] else { return false }
            return !isInColumn(card) || selection.contains(card.columnUID!) })
        guard !ids.isEmpty else { return }
        perform("Bewegen", on: ids) {
            for id in ids { if let c = cards[id] { setRect(of: c, to: rect(of: c).offsetBy(dx: dx, dy: dy)) } }
        }
    }

    func resizeSelection(dw: Double, dh: Double) {
        let before = trackAll()
        resizeSelectionNow(dw: dw, dh: dh)
        registerDiff("Größe ändern", before: before)
    }

    private func resizeSelectionNow(dw: Double, dh: Double) {
        for id in selection {
            guard let c = cards[id], canResize(c) else { continue }
            if c.kind == .column {
                setRect(of: c, to: CGRect(x: c.x, y: c.y, width: max(ColumnLayout.minWidth, c.width + dw), height: c.height))
                relayoutColumn(id)
                continue
            }
            if c.kind == .tasks {
                // Die Höhe folgt den Aufgaben (S-050).
                setRect(of: c, to: CGRect(x: c.x, y: c.y, width: max(160, c.width + dw), height: c.height))
                continue
            }
            // Erst begrenzen, dann CGRect bauen: CGRect macht aus negativer Breite eine positive.
            if c.kind == .image {
                let ratio = c.height / max(c.width, 1)
                let w = c.width + (dw != 0 ? dw : dh / ratio)
                setRect(of: c, to: CardGeometry.resizedKeepingAspect(rect(of: c), bottomRight: CGPoint(x: c.x + w, y: c.y)))
                continue
            }
            let size = CardGeometry.clampedSize(width: c.width + dw, height: c.height + dh)
            setRect(of: c, to: CGRect(origin: CGPoint(x: c.x, y: c.y), size: size))
        }
    }

    /// S-012: löscht die ausgewählten Karten, als ein Schritt zum Widerrufen (S-022).
    /// Fixierte Karten bleiben liegen (S-037). Eine Spalte nimmt ihre Karten mit (S-035).
    /// Board-Karten mit Inhalt fragen vorher nach (S-032).
    func deleteSelection(actionName: String = "Löschen") {
        guard let context = board?.modelContext, !selection.isEmpty else { return }
        let ids = Set(expanded(selection).filter { cards[$0]?.locked == false })
        // S-042: ausgewählte Pfeile und Pfeile an gelöschten Karten gehen mit.
        let arrowIDs = selection.intersection(arrows.keys).union(arrowsTouching(ids))
        guard !ids.isEmpty || !arrowIDs.isEmpty else {
            announce("Fixierte Karten bleiben liegen")
            model?.showNotice("Fixierte Karten lassen sich erst nach „Fixierung lösen“ löschen.")
            return
        }
        let full = ids.compactMap { cards[$0] }.filter { $0.kind == .board }.compactMap(target(of:))
            .filter { BoardTree.cardCount(of: $0) > 0 }
        if let first = full.first {
            let count = full.reduce(0) { $0 + BoardTree.cardCount(of: $1) }
            let title = full.count == 1 ? "„\(first.name)“ löschen?" : "\(full.count) Boards löschen?"
            let what = full.count == 1 ? (count == 1 ? "Das Board und seine Karte werden" : "Das Board und seine \(count) Karten werden")
                : "Die Boards und ihre \(count) Karten werden"
            guard confirm(title, "\(what) in den Papierkorb gelegt. Du kannst das mit ⌘Z widerrufen oder sie dort 30 Tage lang zurückholen.") else { return }
        }
        let before = trackAll()
        let old = columns(of: ids)
        // S-054: Gelöschtes kommt in den Papierkorb (Ausschneiden und Radieren nicht).
        if actionName == "Löschen" {
            Trash.add(cards: ids.compactMap { cards[$0] } + arrowIDs.compactMap { arrows[$0] }, from: board, in: context)
            model?.trashVersion += 1
        }
        for id in ids {
            if let card = cards[id] { context.delete(card) }
            removeLayer(id)
        }
        for id in arrowIDs {
            if let arrow = arrows[id] { context.delete(arrow) }
            removeArrowLayer(id)
        }
        relayoutColumns(old.subtracting(ids))
        selection = []
        model?.scheduleSave()
        updateAccessibility()
        registerDiff(actionName, before: before)
    }

    func select(_ ids: Set<UUID>) { selection = ids.filter { cards[$0] != nil || arrows[$0] != nil } }

    private func selectionChanged(from old: Set<UUID>) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in old.subtracting(selection) {
            layers[id]?.isSelected = false
            arrowLayers[id]?.isSelected = false
        }
        for id in selection.subtracting(old) {
            layers[id]?.isSelected = true
            arrowLayers[id]?.isSelected = true
        }
        CATransaction.commit()
        for id in selection {
            layers[id]?.isActive = selectionActive
            arrowLayers[id]?.isActive = selectionActive
        }
        if let pending = pendingChange, !selection.contains(pending.id) { commitPendingChange() }
        // Leserichtung: von oben nach unten, dann von links nach rechts.
        let ordered = selection.compactMap { cards[$0] }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map(\.uid)
        if model?.selectedCards != ordered { model?.selectedCards = ordered }
        MenuState.shared.update(selectedLink: selectedLink != nil)
        MenuState.shared.update(hasSelection: !selection.isEmpty)
        MenuState.shared.update(selectionLocked: selectionLocked)
    }

    /// Ausgewählte Karten zeigen die Akzentfarbe nur, solange die Fläche den Tastaturfokus
    /// hat; sonst sind sie grau umrandet, wie eine Auswahl in einer inaktiven Liste (S-026).
    private(set) var selectionActive = true

    func updateSelectionActive() {
        let active = window?.isKeyWindow == true && (window?.firstResponder === self || editingID != nil)
        guard active != selectionActive else { return }
        selectionActive = active
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in selection {
            layers[id]?.isActive = active
            arrowLayers[id]?.isActive = active
        }
        CATransaction.commit()
    }

    // MARK: Bearbeiten (S-009)

    func beginEditing(_ id: UUID) {
        // S-009 Text bearbeiten, S-019 Titel einer Linkkarte bearbeiten. Bilder haben keinen Text.
        guard let card = cards[id], card.kind != .image, card.kind != .shortcut, card.kind != .stroke else { return }
        // Sticker haben keinen Text: Doppelklick wählt ein anderes Emoji (S-059).
        if card.kind == .sticker {
            selection = [id]
            showStickerPicker(for: id)
            return
        }
        if card.kind == .board && target(of: card) == nil { return }
        if editingID != nil { endEditing() }
        selection = [id]
        if editBefore == nil { editBefore = snapshot([id]) }
        // Wächst eine Karte in einer Spalte, rücken die Karten darunter nach; das gehört zum selben Schritt.
        if isInColumn(card), let column = card.columnUID {
            columnBefore = snapshot(members(of: column).map(\.uid) + [column])
        }
        if card.kind == .board { boardNameBefore = target(of: card)?.name }
        editingID = id
        layers[id]?.isEditing = true
        if card.kind == .tasks { editingTasks = TaskList.decode(card.items) }
        let start = switch card.kind {
        case .link: card.linkTitle
        case .board: target(of: card)?.name ?? ""
        case .tasks: TaskList.editorText(editingTasks ?? [])
        default: card.text
        }
        let editorFont = card.kind == .table || card.kind == .kanban
            ? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            : CardFonts.font(CardFont.named(card.font), weight: card.kind == .column || card.kind == .frame ? .semibold : .regular)
        let editor = CardEditor(text: start, textColor: CardPalette.text(tint(of: card)), font: editorFont,
                                alignment: card.kind == .shape ? .center : .natural) { [weak self] text in self?.textChanged(text) } onEnd: { [weak self] in
            self?.endEditing()
        }
        self.editor = editor
        editor.onCommand = { [weak self] selector in self?.editorCommand(selector, editing: id) ?? false }
        if card.kind == .tasks { editor.setLineHeight(TaskLayout.rowHeight) }
        addSubview(editor)
        layoutEditor()
        editor.focus()
        if card.kind == .board { editor.selectAllText() }
    }

    func endEditing() {
        commitPendingChange()
        guard let id = editingID else { return }
        editingID = nil
        let editor = self.editor
        self.editor = nil
        editor?.removeFromSuperview()
        layers[id]?.isEditing = false
        let before = editBefore ?? snapshot([id])
        editBefore = nil
        if let tasks = editingTasks, let card = cards[id], card.kind == .tasks {
            // Leere Zeilen fallen weg; Häkchen und Datum bleiben an ihrer Aufgabe (S-050).
            let kept = TaskList.merged(tasks, lines: tasks.map(\.text), dropEmpty: true)
            card.items = TaskList.encode(kept)
            fitTaskList(card)
        }
        editingTasks = nil
        let wasNew = before[id] == .some(nil)
        let kind = cards[id]?.kind
        let isNote = kind == .text && cards[id]?.color.isEmpty == false
        let column = cards[id].flatMap { isInColumn($0) ? $0.columnUID : nil }
        defer {
            let name = switch (wasNew, kind) {
            case (true, .board): "Neues Board"
            case (true, .column): "Neue Spalte"
            case (true, .tasks): "Neue Aufgabenliste"
            case (true, .shape): "Neue Form"
            case (true, .frame): "Neuer Rahmen"
            case (true, .table): "Neue Tabelle"
            case (true, .timeline): "Neuer Zeitstrahl"
            case (true, .kanban): "Neues Kanban"
            case (false, .frame): "Titel bearbeiten"
            case (false, .tasks): "Aufgaben bearbeiten"
            case (false, .swatch): "Titel bearbeiten"
            case (true, _): isNote ? "Neuer Notizzettel" : "Neue Textkarte"
            case (false, .link), (false, .column): "Titel bearbeiten"
            case (false, .board): "Umbenennen"
            default: "Bearbeiten"
            }
            registerStep(name, before: before.merging(columnBefore ?? [:]) { a, _ in a },
                         after: snapshot(Set([id]).union(columnBefore?.keys ?? [:].keys)))
            columnBefore = nil
        }
        if let card = cards[id] {
            let emptyStructure = (card.kind == .table || card.kind == .timeline) && CardGeometry.isEmptyText(card.text)
            if (card.kind == .text && CardGeometry.isEmptyText(card.text)) || (card.kind == .tasks && TaskList.decode(card.items).isEmpty)
                || emptyStructure {
                // S-008: Eine leere Karte verschwindet beim Verlassen wieder, mit ihren Pfeilen (Mindmap, S-064).
                for arrowID in arrowsTouching([id]) {
                    if let arrow = arrows[arrowID] { arrow.modelContext?.delete(arrow) }
                    removeArrowLayer(arrowID)
                }
                card.modelContext?.delete(card)
                removeLayer(id)
                if let column {
                    relayoutColumn(column)
                } else if wasNew, let extra = columnBefore, let context = model?.container.mainContext {
                    // Eine leer verworfene Mindmap-Karte: die Geschwister rücken an ihren alten Platz,
                    // sonst bliebe ein Schritt ohne sichtbaren Sinn (S-064).
                    let moved = extra.filter { $0.key != id && $0.value != nil }
                    if !moved.isEmpty {
                        _ = CardHistory.apply(moved, in: context)
                        reloadCards()
                    }
                }
                updateAccessibility()
            } else if card.kind == .board, let board = target(of: card) {
                // Ein leerer Name wird abgelehnt, das Board behält den alten (S-002).
                board.name = BoardName.clean(board.name) ?? boardNameBefore ?? "Neues Board"
                refresh(card)
            } else {
                refresh(card)
            }
        }
        boardNameBefore = nil
        model?.scheduleSave()
        window?.makeFirstResponder(self)
    }

    /// Text übernehmen; wächst der Text über die Karte hinaus, wächst die Karte mit.
    private func textChanged(_ text: String) {
        guard let id = editingID, let card = cards[id] else { return }
        card.modifiedAt = .now
        if card.kind == .link {
            card.linkTitle = text
            refresh(card)
            model?.scheduleSave()
            return
        }
        if card.kind == .board {
            target(of: card)?.name = text
            refresh(card)
            model?.scheduleSave()
            return
        }
        if card.kind == .tasks {
            // Eine Aufgabe pro Zeile; die Karte wächst mit (S-050).
            let lines = text.components(separatedBy: "\n")
            editingTasks = TaskList.merged(editingTasks ?? [], lines: lines)
            let height = TaskLayout.height(count: lines.count)
            if card.height != height { card.height = height }
            if let column = card.columnUID, isInColumn(card) { relayoutColumn(column) }
            refresh(card)
            layoutEditor()
            model?.scheduleSave()
            return
        }
        card.text = text
        if [.table, .timeline, .kanban, .frame].contains(card.kind) {
            fitStructured(card)
            refresh(card)
            layoutEditor()
            model?.scheduleSave()
            return
        }
        if card.kind == .column || card.kind == .audio || card.kind == .swatch {
            refresh(card)
            model?.scheduleSave()
            return
        }
        if isInColumn(card), let column = card.columnUID {
            relayoutColumn(column)
            layoutEditor()
            return
        }
        if card.kind == .shape {
            // Formen behalten ihre Größe; langer Text wird im Editor gescrollt und auf der Karte gekürzt.
            refresh(card)
            model?.scheduleSave()
            return
        }
        let needed = CardEditor.height(for: text, width: card.width, font: CardFonts.font(CardFont.named(card.font))) + 2 * CardLayer.textInset.height
        if needed > card.height { card.height = needed }
        refresh(card)
        layoutEditor()
        model?.scheduleSave()
    }

    private func layoutEditor() {
        guard let editor, let id = editingID, let card = cards[id] else { return }
        var canvasRect = rect(of: card)
        if card.kind == .column { canvasRect.size.height = ColumnLayout.headerHeight }
        if card.kind == .board { canvasRect = CGRect(x: card.x, y: card.y + 36, width: card.width, height: max(card.height - 36, 40)) }
        if card.kind == .tasks {
            // Neben den Kreisen; die Zeilen stehen im Takt der Aufgaben.
            let inset = TaskLayout.inset + TaskLayout.checkSize + 8 - CardLayer.textInset.width
            let top = TaskLayout.inset - CardLayer.textInset.height - CardEditor.textShift(lineHeight: TaskLayout.rowHeight)
            canvasRect = CGRect(x: card.x + inset, y: card.y + top, width: max(card.width - inset, 40), height: max(card.height - top, 40))
        }
        if card.kind == .swatch {
            canvasRect = CGRect(x: card.x, y: card.y + card.height - SwatchLayout.textHeight, width: card.width, height: SwatchLayout.textHeight)
        }
        if card.kind == .frame {
            canvasRect = CGRect(x: card.x + 6, y: card.y, width: max(card.width - 12, 40), height: FrameGeometry.titleHeight)
        }
        if [.table, .timeline, .kanban].contains(card.kind) {
            // Bearbeitet wird der Text dahinter: eine Zeile pro Zeile, Spalten mit Tab getrennt.
            canvasRect.size.height = max(canvasRect.height, CardEditor.height(for: card.text, width: card.width) + 2 * CardLayer.textInset.height)
        }
        if card.kind == .shape {
            // Der Editor steht über dem Textbereich der Form (der Editor rückt selbst um textInset ein).
            let inner = ShapeGeometry.textRect(ShapeKind.named(card.shape), size: CGSize(width: card.width, height: card.height))
            canvasRect = inner.offsetBy(dx: card.x, dy: card.y)
                .insetBy(dx: -CardLayer.textInset.width, dy: -CardLayer.textInset.height)
        }
        let r = viewport.viewRect(fromCanvas: canvasRect, viewSize: bounds.size)
        editor.place(viewRect: r, canvasSize: canvasRect.size)
    }

    // MARK: VoiceOver

    /// VoiceOver-Elemente werden erst gebaut, wenn VoiceOver danach fragt.
    var accessibilityCache: [NSAccessibilityElement]?

    func updateAccessibility() {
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
        var elements: [NSAccessibilityElement] = sorted.map { card in
            let element = NSAccessibilityElement()
            let id = card.uid
            var actions: [NSAccessibilityCustomAction] = []
            switch card.kind {
            case .text, .shape, .table, .timeline, .kanban, .frame:
                actions.append(NSAccessibilityCustomAction(name: "Bearbeiten") { [weak self] in
                    MainActor.assumeIsolated { self?.beginEditing(id) }
                    return true
                })
            case .link, .audio:
                if card.isPlayable {
                    actions.append(NSAccessibilityCustomAction(name: "Abspielen oder anhalten") { [weak self] in
                        MainActor.assumeIsolated { self?.toggleMedia(id) }
                        return true
                    })
                }
                if card.kind == .audio {
                    actions.append(NSAccessibilityCustomAction(name: "Titel bearbeiten") { [weak self] in
                        MainActor.assumeIsolated { self?.beginEditing(id) }
                        return true
                    })
                    break
                }
                actions.append(NSAccessibilityCustomAction(name: "Im Browser öffnen") { [weak self] in
                    MainActor.assumeIsolated { self?.openLink(id) }
                    return true
                })
                actions.append(NSAccessibilityCustomAction(name: "Titel bearbeiten") { [weak self] in
                    MainActor.assumeIsolated { self?.beginEditing(id) }
                    return true
                })
            case .image:
                actions.append(NSAccessibilityCustomAction(name: "Im Finder zeigen") { [weak self] in
                    MainActor.assumeIsolated { self?.revealImage(id) }
                    return true
                })
            case .board, .shortcut:
                actions.append(NSAccessibilityCustomAction(name: "Öffnen") { [weak self] in
                    MainActor.assumeIsolated { self?.openBoard(id) }
                    return true
                })
                if card.kind == .board {
                    actions.append(NSAccessibilityCustomAction(name: "Umbenennen") { [weak self] in
                        MainActor.assumeIsolated { self?.beginEditing(id) }
                        return true
                    })
                }
            case .column, .swatch:
                actions.append(NSAccessibilityCustomAction(name: "Titel bearbeiten") { [weak self] in
                    MainActor.assumeIsolated { self?.beginEditing(id) }
                    return true
                })
            case .tasks:
                actions.append(NSAccessibilityCustomAction(name: "Bearbeiten") { [weak self] in
                    MainActor.assumeIsolated { self?.beginEditing(id) }
                    return true
                })
                for (index, item) in TaskList.decode(card.items).enumerated().prefix(20) {
                    actions.append(NSAccessibilityCustomAction(name: item.done ? "Wieder öffnen: \(item.text)" : "Abhaken: \(item.text)") { [weak self] in
                        MainActor.assumeIsolated { self?.toggleTask(id, index: index) }
                        return true
                    })
                }
            case .sticker:
                actions.append(NSAccessibilityCustomAction(name: "Emoji ändern") { [weak self] in
                    MainActor.assumeIsolated { self?.showStickerPicker(for: id) }
                    return true
                })
            case .arrow, .stroke:
                break
            }
            element.setAccessibilityCustomActions(actions + [
                NSAccessibilityCustomAction(name: "Löschen") { [weak self] in
                    MainActor.assumeIsolated {
                        self?.select([id])
                        self?.deleteSelection()
                    }
                    return true
                },
            ])
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityLabel(accessibilityLabelText(of: card))
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(viewport.viewRect(fromCanvas: rect(of: card), viewSize: bounds.size))
            return element
        }
        elements += arrowAccessibilityElements()
        accessibilityCache = elements
        return elements
    }

    func accessibilityLabelText(of card: Card) -> String {
        let base = accessibilityBaseLabel(of: card)
        return card.locked ? "\(base), fixiert" : base
    }

    private func accessibilityBaseLabel(of card: Card) -> String {
        switch card.kind {
        case .text:
            if let color = CardColor.named(card.color) { return "Notizzettel \(color.title): \(card.text)" }
            return "Textkarte: \(card.text)"
        case .link:
            let title = LinkAddress.displayTitle(title: card.linkTitle, address: card.linkURL)
            if card.spotifyURI != nil {
                let artist = card.artist.isEmpty ? "" : " von \(card.artist)"
                return "Spotify: \(title)\(artist)\(model?.player.playingCard == card.uid ? ", spielt" : "")"
            }
            return "Link: \(title), \(LinkAddress.domain(of: card.linkURL))"
        case .audio:
            let artist = card.artist.isEmpty ? "" : " von \(card.artist)"
            let missing = model?.audio.exists(card.mediaFile) == true ? "" : ", Datei fehlt"
            let playing = model?.player.playingCard == card.uid ? ", spielt" : ""
            return "Audio: \(card.text.isEmpty ? "ohne Titel" : card.text)\(artist)\(missing)\(playing)"
        case .image:
            if layers[card.uid]?.content == .image(missing: true) { return "Bildkarte, Bild fehlt" }
            return card.text.isEmpty ? "Bildkarte" : "Bildkarte, \(card.text)"
        case .board:
            guard let target = target(of: card) else { return "Board gelöscht" }
            let n = BoardTree.cardCount(of: target)
            return "Board \(target.name), \(n == 1 ? "1 Karte" : "\(n) Karten")"
        case .shortcut:
            return target(of: card).map { "Verknüpfung zu \($0.name)" } ?? "Verknüpfung, Board gelöscht"
        case .column:
            let n = members(of: card.uid).count
            let title = card.text.isEmpty ? "ohne Titel" : card.text
            return "Spalte \(title), \(n == 1 ? "1 Karte" : "\(n) Karten")"
        case .arrow:
            return arrowLabel(card)
        case .stroke:
            return strokeLabel(card)
        case .tasks:
            let items = TaskList.decode(card.items)
            let overdue = items.filter { TaskList.isOverdue($0) }.count
            return "Aufgabenliste, \(TaskList.summary(items))\(overdue > 0 ? ", \(overdue) überfällig" : "")"
        case .swatch:
            let value = SwatchColor(hex: card.swatch)?.text(SwatchFormat.named(card.swatchFormat)) ?? card.swatch
            return card.text.isEmpty ? "Farbkarte \(value)" : "Farbkarte \(card.text), \(value)"
        case .sticker:
            return "Sticker \(StickerSet.clean(card.text))"
        case .shape:
            let shape = ShapeKind.named(card.shape).title
            return card.text.isEmpty ? "Form \(shape)" : "Form \(shape): \(card.text)"
        case .frame:
            let n = frameMembers(of: card.uid).count
            return "Rahmen \(card.text.isEmpty ? "ohne Titel" : card.text), \(n == 1 ? "1 Karte" : "\(n) Karten")"
        case .table:
            let table = TableData.parse(card.text)
            return "Tabelle, \(max(table.rows.count - 1, 0)) Zeilen: \(table.rows.first?.joined(separator: ", ") ?? "")"
        case .timeline:
            let entries = Timeline.parse(card.text)
            return "Zeitstrahl: " + entries.map { $0.dateText.isEmpty ? $0.label : "\($0.dateText) \($0.label)" }.joined(separator: "; ")
        case .kanban:
            let board = KanbanBoard.parse(card.text)
            return "Kanban: " + board.lanes.map { "\($0.title) \($0.items.count)" }.joined(separator: ", ")
        }
    }

    func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    // MARK: Für Selbsttest und Messung

    var cardCount: Int { cards.count }
    var isEditingTasks: Bool { editingTasks != nil }
    var hasPendingChange: Bool { pendingChange != nil }

    /// Namen der VoiceOver-Aktionen einer Karte, so wie VoiceOver sie bekommt.
    func accessibilityActionNames(of card: Card) -> [String] {
        let label = accessibilityLabelText(of: card)
        let element = (accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            .first { $0.accessibilityLabel() == label }
        return element?.accessibilityCustomActions()?.map(\.name) ?? []
    }
    func card(_ id: UUID) -> Card? { cards[id] }
    func isImageMissing(_ id: UUID) -> Bool { layers[id]?.content == .image(missing: true) }
    func loadedImageStep(_ id: UUID) -> Int { layers[id]?.loadedStep ?? 0 }
    var imagesLoading: Int { _loader?.pending ?? 0 }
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
