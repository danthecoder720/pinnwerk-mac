import AppKit
import SwiftData
import PinnwerkKit

/// Was man im Zeichenmodus in der Hand hat: einen der drei Stifte oder den Radierer (S-044, S-045).
enum DrawTool: String, CaseIterable, Identifiable {
    case fineliner, marker, highlighter, eraser

    var id: String { rawValue }
    var pen: Pen? { Pen(rawValue: rawValue) }
    var title: String { pen?.title ?? "Radierer" }

    var symbol: String {
        switch self {
        case .fineliner: "pencil.tip"
        case .marker: "paintbrush.pointed"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        }
    }

    /// Taste im Zeichenmodus: 1 bis 4.
    var key: String {
        switch self {
        case .fineliner: "1"
        case .marker: "2"
        case .highlighter: "3"
        case .eraser: "4"
        }
    }

    var help: String {
        switch self {
        case .fineliner: "Fineliner: dünne Linie zum Schreiben und Skizzieren (\(key))"
        case .marker: "Marker: kräftige Linie zum Hervorheben (\(key))"
        case .highlighter: "Leuchtstift: breit und durchscheinend, Text bleibt lesbar (\(key))"
        case .eraser: "Radierer: über Striche ziehen löscht sie (\(key))"
        }
    }
}

/// Zeichnen (Phase 10b, S-044 bis S-046). Ein Strich ist eine Karte der Art `.stroke`. So
/// gehen Auswählen, Verschieben, Größe ändern, Löschen, Widerrufen, Kopieren und die
/// Sicherung ohne Sonderweg. Getroffen wird ein Strich nur auf seiner Linie, nicht auf der
/// leeren Fläche in seinem Rechteck, damit er nichts darunter verdeckt.
extension BoardCanvasView {
    // MARK: Zeichenmodus

    /// Werkzeug „Stift“ an oder aus. Solange es an ist, zeichnet Ziehen auf der Fläche.
    func setDrawMode(_ on: Bool) {
        guard let model else { return }
        if on, model.arrowMode { setArrowMode(false) }
        if model.drawMode != on { model.drawMode = on }
        MenuState.shared.update(drawMode: on)
        cancelDrawing()
        window?.invalidateCursorRects(for: self)
        if on {
            if editingID != nil { endEditing() }
            selection = []
            window?.makeFirstResponder(self)
            announce("Zeichnen mit \(model.drawTool.title)")
            model.showNotice("Zeichne auf der Fläche. 1 bis 4 wechselt den Stift, Esc beendet.")
        }
    }

    /// Stift oder Radierer wählen; schaltet den Zeichenmodus ein.
    func chooseDrawTool(_ tool: DrawTool) {
        guard let model else { return }
        model.drawTool = tool
        if !model.drawMode { setDrawMode(true) } else { announce(tool.title) }
        window?.invalidateCursorRects(for: self)
    }

    /// Farbe des gewählten Stifts (in der Stiftleiste).
    func choosePenColor(_ color: CardColor?) {
        guard let model, let pen = model.drawTool.pen else { return }
        model.setPenColor(color, for: pen)
        announce(color.map { "Farbe \($0.title)" } ?? "Ohne Farbe")
    }

    /// Der Zeiger im Zeichenmodus: Fadenkreuz für die Stifte, ein Kreis für den Radierer.
    var drawCursor: NSCursor {
        model?.drawTool == .eraser ? Self.eraserCursor : .crosshair
    }

    private static let eraserCursor: NSCursor = {
        let size = CGFloat(BoardCanvasView.eraserRadius * 2 + 2)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            NSColor.white.withAlphaComponent(0.6).setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.7).setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size / 2, y: size / 2))
    }()

    /// Radius des Radierers auf dem Bildschirm.
    static let eraserRadius = 8.0

    // MARK: Zeichnen (S-044)

    /// Mausklick im Zeichenmodus: Strich anfangen oder radieren.
    func beginDraw(at p: CGPoint) {
        guard let model else { return }
        selection = []
        if model.drawTool == .eraser {
            erasing = (last: p, hit: [])
            erase(to: p)
        } else {
            drawingPoints = [p]
            showDrawPreview()
        }
    }

    /// Ziehen im Zeichenmodus.
    func continueDraw(to p: CGPoint) {
        if erasing != nil {
            erase(to: p)
        } else if var points = drawingPoints, let last = points.last {
            // Sehr dichte Punkte bringen nichts, außer Arbeit.
            guard hypot(p.x - last.x, p.y - last.y) >= 0.75 / CGFloat(viewport.zoom) else { return }
            points.append(p)
            drawingPoints = points
            showDrawPreview()
        }
    }

    /// Loslassen im Zeichenmodus: Strich anlegen bzw. die radierten Striche löschen.
    func endDraw() {
        if let state = erasing {
            erasing = nil
            guard !state.hit.isEmpty else { return }
            selection = state.hit
            deleteSelection(actionName: "Radieren")
            announce(state.hit.count == 1 ? "1 Strich radiert" : "\(state.hit.count) Striche radiert")
        } else if let points = drawingPoints {
            drawingPoints = nil
            hideDrawPreview()
            guard let pen = model?.drawTool.pen else { return }
            let simple = StrokeGeometry.simplified(points, tolerance: 0.35 / CGFloat(viewport.zoom))
            createStroke(points: simple, pen: pen, color: model?.penColor(pen))
        }
    }

    /// Bricht einen angefangenen Strich ab (Esc, Board wechseln, Modus aus).
    func cancelDrawing() {
        drawingPoints = nil
        if let state = erasing {
            for id in state.hit { layers[id]?.isHidden = false }
            erasing = nil
        }
        hideDrawPreview()
    }

    /// Legt einen Strich aus Punkten der Fläche an, als ein Schritt „Zeichnen“.
    @discardableResult
    func createStroke(points: [CGPoint], pen: Pen, color: CardColor?) -> Card? {
        guard let board, let context = board.modelContext,
              let card = StrokeGeometry.card(points: points, pen: pen, color: color) else { return nil }
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        model?.scheduleSave()
        registerCreated([card.uid], name: "Zeichnen")
        updateAccessibility()
        return card
    }

    private func showDrawPreview() {
        guard let points = drawingPoints, let pen = model?.drawTool.pen else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            drawPreview.strokeColor = CardPalette.pen(model?.penColor(pen)).withAlphaComponent(pen.opacity).cgColor
        }
        drawPreview.lineWidth = pen.width
        drawPreview.path = StrokeGeometry.path(through: points)
        drawPreview.isHidden = false
        CATransaction.commit()
    }

    private func hideDrawPreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawPreview.path = nil
        drawPreview.isHidden = true
        CATransaction.commit()
    }

    // MARK: Radieren (S-045)

    /// Striche, über die der Radierer seit dem letzten Punkt gefahren ist, verschwinden sofort;
    /// gelöscht werden sie beim Loslassen, als ein Schritt zum Widerrufen.
    private func erase(to p: CGPoint) {
        guard var state = erasing else { return }
        let radius = Self.eraserRadius / viewport.zoom
        let path = CGRect(x: min(state.last.x, p.x), y: min(state.last.y, p.y),
                          width: abs(p.x - state.last.x), height: abs(p.y - state.last.y))
        for card in cards.values where card.kind == .stroke && !card.locked && !state.hit.contains(card.uid) {
            let pen = Pen.named(card.pen)
            let reach = CGFloat(radius + pen.width / 2)
            guard rect(of: card).insetBy(dx: -reach, dy: -reach).intersects(path.insetBy(dx: -1, dy: -1)) else { continue }
            if StrokeGeometry.touches(strokePoints(of: card), from: state.last, to: p, radius: reach) {
                state.hit.insert(card.uid)
                layers[card.uid]?.isHidden = true
            }
        }
        state.last = p
        erasing = state
    }

    // MARK: Treffen

    /// Die Punkte eines Strichs auf der Fläche.
    func strokePoints(of card: Card) -> [CGPoint] {
        StrokeGeometry.points(StrokeGeometry.decode(card.ink), in: rect(of: card), pen: Pen.named(card.pen))
    }

    /// Die oberste Karte unter dem Zeiger. Striche zählen nur auf ihrer Linie (mit 6 Punkten
    /// Spielraum), ausgewählte auch in ihrem Rahmen, damit man sie dort greifen kann.
    /// `strokes: false` überspringt Striche (Pfeile verbinden nur Karten).
    func topmost(at p: CGPoint, strokes: Bool = true) -> UUID? {
        let tolerance = 6 / CGFloat(viewport.zoom)
        return items.filter { item in
            guard item.rect.contains(p) else { return false }
            // Rahmen fasst man an der Titelzeile und am Rand an; innen zieht man einen Auswahlrahmen auf (S-065).
            if let card = cards[item.id], card.kind == .frame { return FrameGeometry.grabs(p, frame: item.rect, zoom: viewport.zoom) }
            guard let card = cards[item.id], card.kind == .stroke else { return true }
            guard strokes else { return false }
            if selection.contains(item.id) { return true }
            let reach = tolerance + CGFloat(Pen.named(card.pen).width / 2)
            return StrokeGeometry.distance(from: p, toPolyline: strokePoints(of: card)) <= reach
        }.max { $0.z < $1.z }?.id
    }

    /// Text für VoiceOver: „Strich mit Marker, Koralle“.
    func strokeLabel(_ card: Card) -> String {
        let base = "Strich mit \(Pen.named(card.pen).title)"
        return CardColor.named(card.color).map { "\(base), \($0.title)" } ?? base
    }

    // MARK: Für Selbsttest und Messung

    var isDrawing: Bool { drawingPoints != nil || erasing != nil }
    var isDrawPreviewVisible: Bool { !drawPreview.isHidden && drawPreview.path != nil }
}
