import AppKit
import QuartzCore
import PinnwerkKit

/// Eine Karte als Core-Animation-Ebene. Eigenes Bedienelement, weil das System keine
/// freie, zoombare Fläche hat. Ebenen statt SwiftUI-Views, damit Verschieben und
/// Zoomen auch bei 500 Karten nur die Grafikkarte beschäftigen (S-014).
/// Farben und Maße folgen dem System: Kartenfläche = controlBackgroundColor,
/// Rand = separatorColor, Text = labelColor 13 pt, Auswahl = Akzentfarbe.
nonisolated final class CardLayer: CALayer {
    static let cornerRadius: CGFloat = 10
    static let textInset = CGSize(width: 12, height: 12)
    static let fontSize: CGFloat = 13

    let uid: UUID
    private let textLayer = CardTextLayer()
    private let handleLayer = CAShapeLayer()
    /// Kleines Schloss oben rechts bei fixierten Karten (S-037).
    private let lockLayer = CALayer()
    /// Nur bei Bildkarten: das Bild, randlos in die Karte eingepasst.
    private var imageLayer: CALayer?
    /// Nur bei Strichen: der Strich als Pfad, ohne Kartenfläche, Rand und Schatten (S-044).
    private var strokeLayer: CAShapeLayer?
    /// Nur bei Formen (S-060): der Umriss als Fläche mit Rand.
    private var shapeLayer: CAShapeLayer?
    /// Für den Selbsttest: der gezeichnete Umriss einer Form.
    var shapePath: CGPath? { shapeLayer?.path }

    /// Was die Karte zeigt. Text- und Linkkarten zeichnen ihn, Bildkarten zeigen ihr Bild.
    private(set) var content: CardContent = .text("")
    /// Bildkarten: Dateiname und die geladene bzw. angefragte Auflösung (S-017).
    var imageFile = ""
    private(set) var loadedStep = 0
    var requestedStep = 0

    var isSelected = false { didSet { if oldValue != isSelected { restyle() } } }
    /// Hat die Fläche den Fokus? Sonst ist die Auswahl grau statt in der Akzentfarbe.
    var isActive = true { didSet { if oldValue != isActive && isSelected { restyle() } } }
    /// S-037: fixiert. Zeigt ein Schloss, kein Griff.
    var isLocked = false { didSet { if oldValue != isLocked { restyle(); layoutHandle() } } }
    /// Karten in einer Spalte bekommen ihre Größe von der Spalte, darum kein Griff.
    var canResize = true { didSet { if oldValue != canResize { restyle() } } }
    /// Beim Ziehen über eine Board-Karte oder Spalte: Hier kann man loslassen (S-034, S-035).
    var isDropTarget = false { didSet { if oldValue != isDropTarget { restyle() } } }
    /// Phase 10: Farbe der Karte (Notizzettel, farbige Spalte, Board-Karte in Board-Farbe).
    var tint: CardColor? {
        didSet {
            guard oldValue != tint else { return }
            textLayer.tint = tint
            textLayer.setNeedsDisplay()
            restyle()
        }
    }
    /// Schriftart des Textes (S-061).
    var font: CardFont = .system {
        didSet {
            guard oldValue != font else { return }
            textLayer.font = font
            textLayer.setNeedsDisplay()
        }
    }
    var isEditing = false {
        didSet {
            updateTextVisibility()
            restyle()
        }
    }
    private var zoom: CGFloat = 1
    private var appearance: NSAppearance?
    /// „Kontrast erhöhen“ aus den Bedienungshilfen, gesetzt von der Fläche.
    var highContrast = false

    init(uid: UUID) {
        self.uid = uid
        super.init()
        anchorPoint = .zero
        cornerRadius = Self.cornerRadius
        cornerCurve = .continuous
        shadowOpacity = 1
        shadowRadius = 3
        shadowOffset = CGSize(width: 0, height: 1)
        textLayer.anchorPoint = .zero
        addSublayer(textLayer)
        handleLayer.anchorPoint = .zero
        handleLayer.isHidden = true
        addSublayer(handleLayer)
        lockLayer.anchorPoint = .zero
        lockLayer.isHidden = true
        lockLayer.contentsGravity = .resizeAspect
        addSublayer(lockLayer)
    }

    override init(layer: Any) {
        let other = layer as? CardLayer
        uid = other?.uid ?? UUID()
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    /// Keine eingebauten Animationen: Die Karte folgt dem Zeiger ohne Verzögerung.
    override func action(forKey event: String) -> (any CAAction)? { nil }

    /// Beim Bearbeiten liegt der Editor über dem Text. Aufgabenliste und Farbkarte zeigen
    /// darunter weiter ihre Kreise bzw. ihre Farbe, nur ohne Text.
    private func updateTextVisibility() {
        let keepsShape: Bool = switch content { case .tasks, .swatch: true; default: false }
        textLayer.isHidden = (isEditing && !keepsShape) || content == .image(missing: false) || content.isStroke
        let hides = isEditing && keepsShape
        if textLayer.hidesText != hides {
            textLayer.hidesText = hides
            textLayer.setNeedsDisplay()
        }
    }

    func setContent(_ content: CardContent) {
        guard content != self.content else { return }
        self.content = content
        textLayer.content = content
        updateTextVisibility()
        if content.isStroke, strokeLayer == nil {
            let layer = CAShapeLayer()
            layer.anchorPoint = .zero
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.actions = ["path": NSNull(), "strokeColor": NSNull(), "bounds": NSNull(), "position": NSNull(), "lineWidth": NSNull()]
            insertSublayer(layer, below: handleLayer)
            strokeLayer = layer
        }
        if content.isStroke {
            layoutStroke()
            restyle()
        }
        if case .shape = content {
            if shapeLayer == nil {
                let layer = CAShapeLayer()
                layer.anchorPoint = .zero
                layer.actions = ["path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(), "bounds": NSNull(),
                                 "position": NSNull(), "lineWidth": NSNull()]
                insertSublayer(layer, below: textLayer)
                shapeLayer = layer
            }
            layoutShape()
            restyle()
        } else if shapeLayer != nil {
            shapeLayer?.removeFromSuperlayer()
            shapeLayer = nil
            restyle()
        }
        if case .sticker = content { restyle() }
        textLayer.frame = textFrame
        textLayer.setNeedsDisplay()
        if content.wantsImage || content == .image(missing: true) {
            if imageLayer == nil {
                let layer = CALayer()
                layer.anchorPoint = .zero
                layer.contentsGravity = .resizeAspectFill
                layer.masksToBounds = true
                layer.cornerRadius = Self.cornerRadius
                layer.cornerCurve = .continuous
                layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
                insertSublayer(layer, below: textLayer)
                imageLayer = layer
            }
            layoutImage()
            if content == .image(missing: true) { setImage(nil, step: 0) }
        } else if imageLayer != nil {
            imageLayer?.removeFromSuperlayer()
            imageLayer = nil
            loadedStep = 0
            requestedStep = 0
        }
    }

    /// Bildkarten: das geladene Bild in der Auflösung `step` (nil gibt den Speicher frei).
    func setImage(_ image: CGImage?, step: Int) {
        imageLayer?.contents = image
        loadedStep = image == nil ? 0 : step
        if image == nil { requestedStep = 0 }
    }

    private var textFrame: CGRect {
        if case .image = content { return bounds.insetBy(dx: 8, dy: 8) }
        if case .column = content { return CGRect(x: Self.textInset.width, y: 10, width: max(bounds.width - 2 * Self.textInset.width, 1), height: max(bounds.height - 20, 1)) }
        if case .media = content { return bounds }
        if case .tasks = content { return bounds }
        if case .swatch = content { return bounds }
        if case .sticker = content { return bounds }
        switch content {
        case .frame: return CGRect(x: 14, y: 8, width: max(bounds.width - 28, 1), height: 24)
        case .table, .timeline, .kanban: return bounds
        default: break
        }
        if case .shape(let shape, _) = content { return ShapeGeometry.textRect(shape, size: bounds.size) }
        if case .linkPreview = content {
            let top = max(0, bounds.height - CardGeometry.linkPreviewTextHeight)
            return CGRect(x: Self.textInset.width, y: top + 10, width: max(bounds.width - 2 * Self.textInset.width, 1),
                          height: max(bounds.height - top - 16, 1))
        }
        return bounds.insetBy(dx: Self.textInset.width, dy: Self.textInset.height)
    }

    func update(frame rect: CGRect) {
        frame = rect
        if case .shape(let shape, _) = content {
            shadowPath = ShapeGeometry.path(shape, in: bounds)
        } else {
            shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.cornerRadius,
                                cornerHeight: Self.cornerRadius, transform: nil)
        }
        textLayer.frame = textFrame
        layoutShape()
        layoutImage()
        layoutStroke()
        layoutHandle()
    }

    /// Wo das Bild liegt: ganze Karte (Bildkarte), oben (Linkvorschau) oder im Cover-Feld.
    private func layoutImage() {
        guard let imageLayer else { return }
        switch content {
        case .linkPreview:
            imageLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - CardGeometry.linkPreviewTextHeight))
            imageLayer.cornerRadius = Self.cornerRadius
            imageLayer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        case .media:
            imageLayer.frame = MediaCardLayout(size: bounds.size).cover
            imageLayer.cornerRadius = 6
            imageLayer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        default:
            imageLayer.frame = bounds
            imageLayer.cornerRadius = Self.cornerRadius
            imageLayer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        }
    }

    /// Der Strich folgt dem Kartenrechteck: Verschieben bewegt ihn, Größe ändern streckt ihn.
    private func layoutStroke() {
        guard let strokeLayer, case .stroke(let pen, _, let points) = content else { return }
        strokeLayer.frame = bounds
        let local = StrokeGeometry.points(points, in: CGRect(origin: .zero, size: bounds.size), pen: pen)
        strokeLayer.path = StrokeGeometry.path(through: local)
        strokeLayer.lineWidth = pen.width
    }

    private func layoutShape() {
        guard let shapeLayer, case .shape(let shape, _) = content else { return }
        shapeLayer.frame = bounds
        shapeLayer.path = ShapeGeometry.path(shape, in: bounds)
    }

    /// Ränder und Griff bleiben auf dem Bildschirm gleich dick, egal bei welcher Zoomstufe.
    func setZoom(_ zoom: CGFloat, backingScale: CGFloat) {
        let scale = min(max(backingScale * zoom, 0.5), 8)
        guard zoom != self.zoom || textLayer.contentsScale != scale else { return }
        self.zoom = zoom
        // Text in der Auflösung rastern, in der er gerade zu sehen ist.
        if textLayer.contentsScale != scale {
            textLayer.contentsScale = scale
            textLayer.setNeedsDisplay()
        }
        restyle()
        layoutHandle()
    }

    /// Liegt die Karte in Sichtweite? Nur dann wird ihr Text gezeichnet.
    var isNearScreen: Bool {
        get { textLayer.drawingEnabled }
        set { if textLayer.drawingEnabled != newValue { textLayer.drawingEnabled = newValue } }
    }

    func apply(appearance: NSAppearance, highContrast: Bool) {
        guard appearance.name != self.appearance?.name || highContrast != self.highContrast else { return }
        self.appearance = appearance
        self.highContrast = highContrast
        textLayer.appearance = appearance
        textLayer.setNeedsDisplay()
        restyle()
    }

    private func restyle() {
        let appearance = appearance ?? NSAppearance.currentDrawing()
        let highContrast = self.highContrast
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if case .stroke(let pen, let color, _) = content {
            // Ein Strich hat keine Kartenfläche; ausgewählt zeigt er einen dünnen Rahmen.
            appearance.performAsCurrentDrawingAppearance {
                backgroundColor = nil
                shadowOpacity = 0
                strokeLayer?.strokeColor = CardPalette.pen(color).withAlphaComponent(pen.opacity).cgColor
                borderColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).withAlphaComponent(0.8).cgColor
                borderWidth = isSelected ? 1 / zoom : 0
                handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
            }
            handleLayer.isHidden = !isSelected || isLocked || !canResize
            lockLayer.isHidden = !isLocked
            return
        }
        if case .sticker = content {
            // Ein Sticker ist nur das Emoji; ausgewählt zeigt er einen dünnen Rahmen.
            appearance.performAsCurrentDrawingAppearance {
                backgroundColor = nil
                shadowOpacity = 0
                borderColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).withAlphaComponent(0.8).cgColor
                borderWidth = isSelected || isDropTarget ? 1.5 / zoom : 0
                handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
            }
            handleLayer.isHidden = !isSelected || isLocked || !canResize
            lockLayer.isHidden = !isLocked
            return
        }
        if case .frame = content {
            // Rahmen: zart getönte, deckende Fläche (die Punkte des Hintergrunds laufen sonst durch
            // den Titel), Rand in der Farbe, kein Schatten.
            appearance.performAsCurrentDrawingAppearance {
                let ink = tint.map(CardPalette.ink) ?? NSColor.secondaryLabelColor
                let base = NSColor.textBackgroundColor.usingColorSpace(.sRGB) ?? .white
                let fill = (tint.map(CardPalette.fill) ?? NSColor.secondaryLabelColor).usingColorSpace(.sRGB) ?? base
                backgroundColor = (base.blended(withFraction: tint == nil ? 0.06 : (dark ? 0.45 : 0.6), of: fill) ?? fill).cgColor
                shadowOpacity = 0
                if isDropTarget || isSelected {
                    borderColor = (isActive || isDropTarget ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
                    borderWidth = 2 / zoom
                } else {
                    borderColor = ink.withAlphaComponent(highContrast ? 1 : 0.55).cgColor
                    borderWidth = (highContrast ? 2 : 1.5) / zoom
                }
                handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
            }
            handleLayer.isHidden = !isSelected || isEditing || isLocked || !canResize
            lockLayer.isHidden = !isLocked
            return
        }
        if let shapeLayer {
            // Form: Fläche und Rand folgen dem Umriss, die Karte selbst ist durchsichtig.
            appearance.performAsCurrentDrawingAppearance {
                backgroundColor = nil
                borderWidth = 0
                shadowOpacity = 1
                shapeLayer.fillColor = CardPalette.fill(tint).cgColor
                if isSelected || isEditing || isDropTarget {
                    shapeLayer.strokeColor = (isActive || isEditing || isDropTarget ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
                    shapeLayer.lineWidth = (isDropTarget ? 3 : 2) / zoom
                } else if let tint, !highContrast {
                    shapeLayer.strokeColor = CardPalette.border(tint).cgColor
                    shapeLayer.lineWidth = 1 / zoom
                } else {
                    shapeLayer.strokeColor = (highContrast ? NSColor.labelColor : NSColor.separatorColor).cgColor
                    shapeLayer.lineWidth = (highContrast ? 1.5 : 1) / zoom
                }
                shadowColor = NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08).cgColor
                shadowRadius = (isEditing ? 8 : 3) / zoom
                shadowOffset = CGSize(width: 0, height: (isEditing ? 3 : 1) / zoom)
                handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
            }
            handleLayer.isHidden = !isSelected || isEditing || isLocked || !canResize
            lockLayer.isHidden = !isLocked
            return
        }
        shadowOpacity = 1
        appearance.performAsCurrentDrawingAppearance {
            if let tint {
                backgroundColor = CardPalette.fill(tint).cgColor
            } else if case .column = content {
                // Spalten sind ein ruhiger, leicht getönter Behälter; die Karten darin heben sich ab.
                backgroundColor = NSColor.windowBackgroundColor.blended(withFraction: dark ? 0.08 : 0.05, of: .labelColor)?.cgColor
            } else {
                backgroundColor = NSColor.controlBackgroundColor.cgColor
            }
            if isDropTarget {
                borderColor = NSColor.controlAccentColor.cgColor
                borderWidth = 3 / zoom
            } else if isSelected || isEditing {
                borderColor = (isActive || isEditing ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
                borderWidth = 2 / zoom
            } else if let tint, !highContrast {
                borderColor = CardPalette.border(tint).cgColor
                borderWidth = 1 / zoom
            } else {
                borderColor = (highContrast ? NSColor.labelColor : NSColor.separatorColor).cgColor
                borderWidth = (highContrast ? 1.5 : 1) / zoom
            }
            shadowColor = NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08).cgColor
            shadowRadius = (isEditing ? 8 : 3) / zoom
            shadowOffset = CGSize(width: 0, height: (isEditing ? 3 : 1) / zoom)
            handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
            if isLocked {
                let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
                    .applying(.init(hierarchicalColor: .secondaryLabelColor))
                let symbol = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config)
                var rect = CGRect(origin: .zero, size: symbol?.size ?? .zero)
                lockLayer.contents = symbol?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
        }
        handleLayer.isHidden = !isSelected || isEditing || isLocked || !canResize
        lockLayer.isHidden = !isLocked
    }

    /// Griff unten rechts: drei kurze Diagonalen in der Akzentfarbe.
    private func layoutHandle() {
        let lock = 12 / zoom
        lockLayer.frame = CGRect(x: bounds.width - lock - 6 / zoom, y: 6 / zoom, width: lock, height: lock)
        let size = CGFloat(CardGeometry.handleSize) / zoom
        handleLayer.frame = CGRect(x: bounds.width - size, y: bounds.height - size, width: size, height: size)
        let path = CGMutablePath()
        let s = size
        for i in 1...3 {
            let d = s * CGFloat(i) / 4
            path.move(to: CGPoint(x: s - d, y: s - 2 / zoom))
            path.addLine(to: CGPoint(x: s - 2 / zoom, y: s - d))
        }
        handleLayer.path = path.copy(strokingWithWidth: 2 / zoom, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}

/// Der Text einer Karte, mit Apples Textsystem gezeichnet: Umbruch wie im Bearbeiten-Modus
/// und ein sauberes „…“, wenn der Text nicht in die Karte passt.
nonisolated final class CardTextLayer: CALayer {
    var content: CardContent = .text("")
    var appearance: NSAppearance?
    var tint: CardColor?
    var font: CardFont = .system
    var hidesText = false
    /// Nur Karten in Sichtweite zeichnen ihren Text (S-014). Ausstehendes wird nachgeholt.
    var drawingEnabled = false {
        didSet { if drawingEnabled && !oldValue && pending { setNeedsDisplay() } }
    }
    private var pending = true

    override func display() {
        guard drawingEnabled else {
            pending = true
            return
        }
        pending = false
        super.display()
    }

    override init() {
        super.init()
        needsDisplayOnBoundsChange = true
    }

    override init(layer: Any) {
        let other = layer as? CardTextLayer
        content = other?.content ?? .text("")
        appearance = other?.appearance
        tint = other?.tint
        font = other?.font ?? .system
        hidesText = other?.hidesText ?? false
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
    override func action(forKey event: String) -> (any CAAction)? { nil }

    override func draw(in ctx: CGContext) {
        if !contentsAreFlipped() {
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: 1, y: -1)
        }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            switch content {
            case .text(let text):
                let string = NSAttributedString(string: text, attributes: [
                    .font: CardFonts.font(font),
                    .foregroundColor: CardPalette.text(tint),
                ])
                string.draw(with: bounds, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            case .sticker(let emoji):
                drawSticker(emoji)
            case .shape(_, let text):
                drawShapeText(text)
            case .link(let title, let domain):
                drawLink(title: title, domain: domain)
            case .image(let missing):
                if missing { drawMissingImage() }
            case .board(let name, let count, let symbol):
                drawBoard(name: name, count: count, symbolName: symbol)
            case .shortcut(let name, let missing, let color):
                drawShortcut(name: name, missing: missing, color: color)
            case .column(let title, let empty):
                drawColumn(title: title, empty: empty)
            case .stroke:
                break
            case .linkPreview(let title, let domain):
                drawLink(title: title, domain: domain)
            case .media(let title, let subtitle, let time, let progress, let playing, let cover, let missing):
                drawMedia(title: title, subtitle: subtitle, time: time, progress: progress, playing: playing, cover: cover, missing: missing)
            case .tasks(let rows):
                drawTasks(rows)
            case .swatch(let r, let g, let b, let name, let value):
                drawSwatch(NSColor(srgbRed: r, green: g, blue: b, alpha: 1), name: name, value: value)
            case .frame(let title):
                drawFrameTitle(title)
            case .table(let table):
                drawTable(table)
            case .timeline(let entries):
                drawTimeline(entries)
            case .kanban(let board):
                drawKanban(board)
            }
        }
        NSGraphicsContext.current = previous
    }

    /// Sticker (S-059): das Emoji, so groß wie die Karte.
    private func drawSticker(_ emoji: String) {
        let size = max(8, min(bounds.width, bounds.height) * 0.82)
        let string = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: size)])
        let s = string.size()
        string.draw(at: CGPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }

    /// Form (S-060): Text mittig im Textbereich der Form; leer ein grauer Hinweis.
    private func drawShapeText(_ text: String) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let empty = text.isEmpty
        let string = NSAttributedString(string: empty ? "Text" : text, attributes: [
            .font: CardFonts.font(font),
            .foregroundColor: empty ? CardPalette.secondaryText(tint).withAlphaComponent(0.5) : CardPalette.text(tint),
            .paragraphStyle: style,
        ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let height = min(bounds.height, ceil(string.boundingRect(with: bounds.size, options: options).height))
        string.draw(with: CGRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height), options: options)
    }

    /// Linkkarte (S-018): Link-Symbol, Titel halbfett, darunter die Domain in Grau.
    private func drawLink(title: String, domain: String) {
        let symbolSize: CGFloat = 16
        let gap: CGFloat = 8
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            .applying(.init(hierarchicalColor: .controlAccentColor))
        if let symbol = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let s = symbol.size
            symbol.draw(in: CGRect(x: (symbolSize - s.width) / 2, y: 1 + (symbolSize - s.height) / 2, width: s.width, height: s.height))
        }
        let x = symbolSize + gap
        let width = bounds.width - x
        let domainFont = NSFont.systemFont(ofSize: 11)
        let domainHeight = ceil(domainFont.ascender - domainFont.descender + domainFont.leading)
        let titleRect = CGRect(x: x, y: 0, width: width, height: max(bounds.height - domainHeight - 2, 16))
        NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold),
            .foregroundColor: CardPalette.text(tint),
        ]).draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let used = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold),
        ]).boundingRect(with: titleRect.size, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]).height
        let domainRect = CGRect(x: x, y: min(ceil(used) + 2, bounds.height - domainHeight), width: width, height: domainHeight)
        NSAttributedString(string: domain, attributes: [
            .font: domainFont,
            .foregroundColor: CardPalette.secondaryText(tint),
        ]).draw(with: domainRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Audio- und Spotify-Karte (S-048, S-049): Cover, Titel, Untertitel und Zeit, rechts
    /// ▶︎/⏸ in einem Kreis, unten der Fortschrittsbalken. Aufbau aus MediaCardLayout.
    private func drawMedia(title: String, subtitle: String, time: String, progress: Double?,
                           playing: Bool, cover: Bool, missing: Bool) {
        let layout = MediaCardLayout(size: bounds.size)
        if !cover {
            let path = NSBezierPath(roundedRect: layout.cover, xRadius: 6, yRadius: 6)
            (tint.map(CardPalette.border) ?? NSColor.labelColor.withAlphaComponent(0.08)).setFill()
            path.fill()
            if let note = symbol(missing ? "exclamationmark.triangle" : "music.note", size: 22, color: CardPalette.secondaryText(tint)) {
                let s = note.size
                note.draw(in: CGRect(x: layout.cover.midX - s.width / 2, y: layout.cover.midY - s.height / 2, width: s.width, height: s.height))
            }
        }
        let titleFont = NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold)
        let small = NSFont.systemFont(ofSize: 11)
        let lineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
        let smallHeight = ceil(small.ascender - small.descender + small.leading)
        let text = layout.text
        NSAttributedString(string: title, attributes: [.font: titleFont, .foregroundColor: CardPalette.text(tint)])
            .draw(with: CGRect(x: text.minX, y: text.minY, width: text.width, height: lineHeight),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        var y = text.minY + lineHeight
        for line in [subtitle, time] where !line.isEmpty && y + smallHeight <= layout.progress.minY + 2 {
            NSAttributedString(string: line, attributes: [.font: small, .foregroundColor: CardPalette.secondaryText(tint)])
                .draw(with: CGRect(x: text.minX, y: y, width: text.width, height: smallHeight),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            y += smallHeight
        }
        if let progress {
            let track = NSBezierPath(roundedRect: layout.progress.insetBy(dx: 0, dy: 2.5), xRadius: 1.5, yRadius: 1.5)
            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            track.fill()
            var done = layout.progress.insetBy(dx: 0, dy: 2.5)
            done.size.width *= CGFloat(min(1, max(0, progress)))
            if done.width > 0 {
                (tint.map(CardPalette.ink) ?? NSColor.controlAccentColor).setFill()
                NSBezierPath(roundedRect: done, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
        let button = layout.playButton
        let fill: NSColor = missing ? NSColor.labelColor.withAlphaComponent(0.15) : (tint.map(CardPalette.ink) ?? .controlAccentColor)
        fill.setFill()
        NSBezierPath(ovalIn: button).fill()
        let glyph = playing ? "pause.fill" : "play.fill"
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold).applying(.init(paletteColors: [.white]))
        if let image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let s = image.size
            // ▶︎ optisch mittig: einen Punkt nach rechts.
            let dx: CGFloat = playing ? 0 : 1
            image.draw(in: CGRect(x: button.midX - s.width / 2 + dx, y: button.midY - s.height / 2, width: s.width, height: s.height))
        }
    }

    /// Aufgabenliste (S-050, S-051): Kreis, Text, rechts die Fälligkeit. Erledigte Aufgaben
    /// haben einen gefüllten Kreis mit Häkchen und sind durchgestrichen.
    private func drawTasks(_ rows: [TaskRow]) {
        let shown = rows.isEmpty ? [TaskRow(text: "Aufgabe", done: false, due: "", overdue: false)] : rows
        let layout = TaskLayout(width: bounds.width, count: shown.count)
        let font = CardFonts.font(self.font)
        let small = NSFont.systemFont(ofSize: 11)
        let accent = tint.map(CardPalette.ink) ?? NSColor.controlAccentColor
        for (i, row) in shown.enumerated() {
            let check = layout.checks[i]
            let circle = NSBezierPath(ovalIn: check.insetBy(dx: 0.75, dy: 0.75))
            if row.done {
                accent.setFill()
                circle.fill()
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold).applying(.init(paletteColors: [.white]))
                if let mark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                    let s = mark.size
                    mark.draw(in: CGRect(x: check.midX - s.width / 2, y: check.midY - s.height / 2, width: s.width, height: s.height))
                }
            } else {
                circle.lineWidth = 1.5
                (row.overdue ? NSColor.systemRed : CardPalette.secondaryText(tint)).setStroke()
                circle.stroke()
            }
            guard !hidesText else { continue }
            let rowRect = layout.rows[i]
            var right = rowRect.maxX
            if !row.due.isEmpty {
                let color: NSColor = row.overdue ? .systemRed : CardPalette.secondaryText(tint)
                let due = NSAttributedString(string: row.due, attributes: [.font: small, .foregroundColor: color])
                let size = due.size()
                right -= size.width
                due.draw(at: CGPoint(x: right, y: rowRect.midY - size.height / 2))
                if row.overdue, let warn = symbol("exclamationmark.circle.fill", size: 10, color: .systemRed) {
                    right -= warn.size.width + 3
                    warn.draw(in: CGRect(x: right, y: rowRect.midY - warn.size.height / 2, width: warn.size.width, height: warn.size.height))
                }
                right -= 8
            }
            let x = check.maxX + 8
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: rows.isEmpty || row.done ? CardPalette.secondaryText(tint) : CardPalette.text(tint),
            ]
            if row.done { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            let text = NSAttributedString(string: row.text.isEmpty ? " " : row.text, attributes: attributes)
            let height = ceil(font.ascender - font.descender + font.leading)
            text.draw(with: CGRect(x: x, y: rowRect.midY - height / 2, width: max(1, right - x), height: height),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    /// Farbkarte (S-052): Farbfläche oben, darunter Name und Farbwert.
    private func drawSwatch(_ color: NSColor, name: String, value: String) {
        let top = max(0, bounds.height - SwatchLayout.textHeight)
        let r = CardLayer.cornerRadius
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: top))
        path.line(to: CGPoint(x: 0, y: r))
        path.appendArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: 180, endAngle: 270)
        path.line(to: CGPoint(x: bounds.width - r, y: 0))
        path.appendArc(withCenter: CGPoint(x: bounds.width - r, y: r), radius: r, startAngle: 270, endAngle: 360)
        path.line(to: CGPoint(x: bounds.width, y: top))
        path.close()
        color.setFill()
        path.fill()
        guard !hidesText else { return }
        let x = CardLayer.textInset.width
        let title = NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold)
        let small = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        if name.isEmpty {
            line(value, font: title, color: CardPalette.text(tint), y: top + 16, x: x)
        } else {
            let next = line(name, font: title, color: CardPalette.text(tint), y: top + 8, x: x)
            line(value, font: small, color: CardPalette.secondaryText(tint), y: next + 1, x: x)
        }
    }

    private func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(hierarchicalColor: color))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    /// Text in einer Zeile ab `y`; gibt die nächste freie Höhe zurück.
    @discardableResult
    private func line(_ text: String, font: NSFont, color: NSColor, y: CGFloat, x: CGFloat = 0, lines: Int = 1) -> CGFloat {
        let height = ceil(font.ascender - font.descender + font.leading) * CGFloat(lines)
        let rect = CGRect(x: x, y: y, width: max(bounds.width - x, 1), height: min(height, max(bounds.height - y, 1)))
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            .draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        return y + height
    }

    /// Board-Karte (S-032): Symbol des Boards in seiner Farbe (S-043), Name halbfett,
    /// darunter die Zahl der Karten.
    private func drawBoard(name: String, count: Int, symbolName: String) {
        if let icon = symbol(symbolName, size: 22, color: tint.map(CardPalette.ink) ?? .controlAccentColor) {
            icon.draw(in: CGRect(origin: CGPoint(x: 0, y: 2), size: icon.size))
        }
        let y = line(name, font: .systemFont(ofSize: CardLayer.fontSize, weight: .semibold), color: CardPalette.text(tint), y: 36, lines: 2)
        let words = count == 0 ? "Leer" : count == 1 ? "1 Karte" : "\(count) Karten"
        line(words, font: .systemFont(ofSize: 11), color: CardPalette.secondaryText(tint), y: min(y + 2, bounds.height - 14))
    }

    /// Verknüpfung (S-033): Pfeil-Symbol in der Farbe des Boards und Name; fehlt das Board, „Board gelöscht“.
    private func drawShortcut(name: String, missing: Bool, color: CardColor?) {
        let icon = symbol(missing ? "questionmark.square.dashed" : "arrow.up.forward.square", size: 15,
                          color: missing ? .secondaryLabelColor : color.map(CardPalette.ink) ?? .controlAccentColor)
        if let icon { icon.draw(in: CGRect(origin: CGPoint(x: 0, y: 1), size: icon.size)) }
        let x: CGFloat = 26
        let next = line(missing ? "Board gelöscht" : name, font: .systemFont(ofSize: CardLayer.fontSize, weight: .semibold),
                        color: missing ? .secondaryLabelColor : .labelColor, y: 0, x: x)
        line(missing ? "Die Verknüpfung führt ins Leere." : "Verknüpfung", font: .systemFont(ofSize: 11),
             color: .secondaryLabelColor, y: next + 2, x: x)
    }

    /// Spalte (S-035): Titel oben, leer ein Hinweis in der Mitte.
    private func drawColumn(title: String, empty: Bool) {
        let titleFont = CardFonts.font(font, weight: .semibold)
        line(title.isEmpty ? "Titel" : title, font: titleFont, color: title.isEmpty ? CardPalette.secondaryText(tint) : CardPalette.text(tint), y: 2)
        guard empty else { return }
        let hint = NSAttributedString(string: "Karten hierher ziehen", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: CardPalette.secondaryText(tint),
        ])
        let size = hint.size()
        let bodyTop = ColumnLayout.headerHeight - 10
        hint.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: bodyTop + (ColumnLayout.emptyBodyHeight - size.height) / 2))
    }

    /// Rahmen (S-065): Titel oben links, halbfett; leer ein grauer Hinweis.
    private func drawFrameTitle(_ title: String) {
        guard !hidesText else { return }
        let font = NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold)
        let color = title.isEmpty ? CardPalette.secondaryText(tint) : (tint.map(CardPalette.ink) ?? CardPalette.text(tint))
        line(title.isEmpty ? "Rahmen" : title, font: font, color: color, y: 2)
    }

    /// Tabelle (S-066): erste Zeile als Kopf, feine Linien, unten die Summen.
    private func drawTable(_ table: TableData) {
        let inset = TableLayout.inset, rowHeight = TableLayout.rowHeight
        let widths = TableLayout.columnWidths(table, width: bounds.width)
        let rows = max(table.rows.count, 1)
        let sums = table.hasSums && table.rows.count > 1
        let lineColor = CardPalette.secondaryText(tint).withAlphaComponent(0.25)
        let body = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let head = NSFont.systemFont(ofSize: 12, weight: .semibold)
        lineColor.setFill()
        for r in 1..<(rows + (sums ? 1 : 0)) {
            let y = inset + Double(r) * rowHeight
            NSBezierPath(rect: CGRect(x: inset, y: y - (r == rows ? 1 : 0.5), width: bounds.width - 2 * inset, height: r == rows ? 1.5 : 0.5)).fill()
        }
        var x = inset
        for c in widths.indices.dropLast() {
            x += widths[c]
            NSBezierPath(rect: CGRect(x: x - 0.25, y: inset, width: 0.5, height: Double(rows + (sums ? 1 : 0)) * rowHeight)).fill() // grid: ok Haarlinie zwischen Spalten
        }
        guard !hidesText else { return }
        func cell(_ text: String, row: Int, column: Int, font: NSFont, color: NSColor, right: Bool) {
            let left = inset + widths.prefix(column).reduce(0, +)
            let style = NSMutableParagraphStyle()
            style.alignment = right ? .right : .left
            style.lineBreakMode = .byTruncatingTail
            let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            let h = ceil(font.ascender - font.descender)
            s.draw(with: CGRect(x: left + 6, y: inset + Double(row) * rowHeight + (rowHeight - h) / 2, width: max(widths[column] - 12, 1), height: h),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        let numeric = table.sums.map { $0 != nil }
        for (r, row) in table.rows.enumerated() {
            for c in 0..<widths.count {
                let text = c < row.count ? row[c] : ""
                cell(text, row: r, column: c, font: r == 0 ? head : body,
                     color: r == 0 ? CardPalette.secondaryText(tint) : CardPalette.text(tint),
                     right: r > 0 && numeric.indices.contains(c) && numeric[c])
            }
        }
        if sums {
            for c in 0..<widths.count {
                let text = c == 0 && !numeric[0] ? "Summe" : table.formattedSum(c)
                cell(text, row: rows, column: c, font: head, color: CardPalette.text(tint), right: c > 0 || numeric[0])
            }
        }
    }

    /// Zeitstrahl (S-067): waagerechte Linie, Punkte nach Datum, abwechselnd Text darüber und darunter.
    private func drawTimeline(_ entries: [TimelineEntry]) {
        let inset = TimelineLayout.inset
        let mid = bounds.height / 2
        let accent = tint.map(CardPalette.ink) ?? NSColor.controlAccentColor
        CardPalette.secondaryText(tint).withAlphaComponent(0.4).setFill()
        NSBezierPath(roundedRect: CGRect(x: inset, y: mid - 1, width: bounds.width - 2 * inset, height: 2), xRadius: 1, yRadius: 1).fill()
        let shown = entries.isEmpty ? [TimelineEntry(date: nil, label: "Ereignis", dateText: "")] : entries
        let positions = Timeline.positions(shown)
        let span = bounds.width - 2 * inset - 24
        let slot = max(bounds.width / CGFloat(max(shown.count, 1)) * 1.6, 64)
        let small = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let body = CardFonts.font(font)
        for (i, entry) in shown.enumerated() {
            let x = CGFloat(inset) + 12 + span * CGFloat(positions[i])
            accent.setFill()
            NSBezierPath(ovalIn: CGRect(x: x - 5, y: mid - 5, width: 10, height: 10)).fill() // grid: ok Punkt auf dem Zeitstrahl
            guard !hidesText else { continue }
            let above = i % 2 == 0
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            let left = min(max(x - slot / 2, 0), bounds.width - slot)
            let date = NSAttributedString(string: entry.dateText, attributes: [.font: small, .foregroundColor: accent, .paragraphStyle: style])
            let label = NSAttributedString(string: entry.label, attributes: [
                .font: body, .foregroundColor: entries.isEmpty ? CardPalette.secondaryText(tint) : CardPalette.text(tint), .paragraphStyle: style,
            ])
            let dh = entry.dateText.isEmpty ? 0 : ceil(small.ascender - small.descender)
            let lh = ceil(body.ascender - body.descender + body.leading) * 2
            if above {
                let bottom = mid - 12
                label.draw(with: CGRect(x: left, y: bottom - lh, width: slot, height: lh), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                date.draw(with: CGRect(x: left, y: bottom - lh - dh - 2, width: slot, height: dh), options: [.usesLineFragmentOrigin])
            } else {
                let top = mid + 12
                date.draw(with: CGRect(x: left, y: top, width: slot, height: dh), options: [.usesLineFragmentOrigin])
                label.draw(with: CGRect(x: left, y: top + dh + 2, width: slot, height: lh), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }
    }

    /// Kanban (S-068): Spalten mit Titel und Zahl, darin die Einträge als kleine Karten.
    private func drawKanban(_ board: KanbanBoard) {
        let layout = KanbanLayout(board: board, size: bounds.size)
        let laneFill = NSColor.labelColor.withAlphaComponent(0.05)
        let itemFill = NSColor.textBackgroundColor.withAlphaComponent(0.9)
        let head = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let body = CardFonts.font(font).withSize(12)
        for (l, lane) in board.lanes.enumerated() where l < layout.lanes.count {
            let r = layout.lanes[l]
            laneFill.setFill()
            NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
            for item in layout.items[l] {
                itemFill.setFill()
                let path = NSBezierPath(roundedRect: item, xRadius: 6, yRadius: 6)
                path.fill()
                NSColor.separatorColor.setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }
            guard !hidesText else { continue }
            let title = NSAttributedString(string: lane.title.isEmpty ? "Spalte" : lane.title, attributes: [
                .font: head, .foregroundColor: CardPalette.text(tint),
            ])
            let count = NSAttributedString(string: "\(lane.items.count)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: CardPalette.secondaryText(tint),
            ])
            let cs = count.size()
            let hy = r.minY + (KanbanLayout.headerHeight - ceil(head.ascender - head.descender)) / 2
            count.draw(at: CGPoint(x: r.maxX - 10 - cs.width, y: hy + 1))
            title.draw(with: CGRect(x: r.minX + 10, y: hy, width: max(r.width - 28 - cs.width, 1), height: 16),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            for (i, text) in lane.items.enumerated() where i < layout.items[l].count {
                let item = layout.items[l][i]
                let h = ceil(body.ascender - body.descender)
                NSAttributedString(string: text, attributes: [.font: body, .foregroundColor: NSColor.labelColor])
                    .draw(with: CGRect(x: item.minX + 8, y: item.midY - h / 2, width: max(item.width - 16, 1), height: h),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }
    }

    /// Bildkarte ohne Datei (S-017): Bildsymbol und „Bild fehlt“ in der Mitte.
    private func drawMissingImage() {
        let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            .applying(.init(hierarchicalColor: .secondaryLabelColor))
        let label = NSAttributedString(string: "Bild fehlt", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let labelSize = label.size()
        let symbol = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.withSymbolConfiguration(config)
        let symbolSize = symbol?.size ?? .zero
        let showSymbol = bounds.height >= symbolSize.height + labelSize.height + 8
        let total = (showSymbol ? symbolSize.height + 4 : 0) + labelSize.height
        var y = (bounds.height - total) / 2
        if showSymbol, let symbol {
            symbol.draw(in: CGRect(x: (bounds.width - symbolSize.width) / 2, y: y, width: symbolSize.width, height: symbolSize.height))
            y += symbolSize.height + 4
        }
        label.draw(at: CGPoint(x: (bounds.width - labelSize.width) / 2, y: y))
    }
}

/// Eine Zeile einer Aufgabenliste, fertig zum Zeichnen.
nonisolated struct TaskRow: Equatable, Sendable {
    var text: String
    var done: Bool
    /// „Morgen 09:00“; leer ohne Datum oder wenn erledigt.
    var due: String
    var overdue: Bool
}

/// Was eine Karte zeigt, fertig aufbereitet für das Zeichnen.
nonisolated enum CardContent: Equatable, Sendable {
    case text(String)
    case link(title: String, domain: String)
    case image(missing: Bool)
    case board(name: String, count: Int, symbol: String)
    /// `color`: Farbe des Ziel-Boards für das Symbol.
    case shortcut(name: String, missing: Bool, color: CardColor?)
    case column(title: String, empty: Bool)
    /// Phase 10b: ein Strich (S-044). `points` liegen bezogen auf die Karte (0 bis 1).
    case stroke(pen: Pen, color: CardColor?, points: [CGPoint])
    /// Phase 10c: Linkkarte mit Vorschaubild oben (S-047).
    case linkPreview(title: String, domain: String)
    /// Phase 10c: Audiokarte oder Spotify-Karte (S-048, S-049). `time` steht unter dem Titel,
    /// `progress` 0 bis 1 (nil: kein Balken), `cover`: ein Bild liegt im Cover-Feld.
    case media(title: String, subtitle: String, time: String, progress: Double?, playing: Bool, cover: Bool, missing: Bool)
    /// Phase 11: Aufgabenliste (S-050) und Farbkarte (S-052).
    case tasks([TaskRow])
    case swatch(r: Double, g: Double, b: Double, name: String, value: String)
    /// Gestalten: Sticker (S-059) und Form mit Text (S-060).
    case sticker(String)
    case shape(ShapeKind, text: String)
    /// Ordnen: Rahmen (S-065), Tabelle (S-066), Zeitstrahl (S-067), Kanban (S-068).
    case frame(title: String)
    case table(TableData)
    case timeline([TimelineEntry])
    case kanban(KanbanBoard)

    var isFrame: Bool { if case .frame = self { true } else { false } }

    var isStroke: Bool { if case .stroke = self { true } else { false } }

    /// Was die Karte zeigt, wenn ihr Bild fehlt.
    var withoutImage: CardContent {
        switch self {
        case .image: .image(missing: true)
        case .linkPreview(let title, let domain): .link(title: title, domain: domain)
        case .media(let t, let s, let time, let p, let playing, _, let missing):
            .media(title: t, subtitle: s, time: time, progress: p, playing: playing, cover: false, missing: missing)
        default: self
        }
    }

    /// Braucht die Karte ein Bild aus dem Bilder-Ordner?
    var wantsImage: Bool {
        switch self {
        case .image(let missing): !missing
        case .linkPreview: true
        case .media(_, _, _, _, _, let cover, _): cover
        default: false
        }
    }
}

/// Das dezente Punktraster der Fläche (S-005). Ohne Zeichnen: Ein einziger Punkt wird von
/// zwei CAReplicatorLayern auf der Grafikkarte vervielfältigt. Pro Bild ändern sich nur
/// Abstand, Anzahl und Versatz (S-014).
nonisolated final class DotGridLayer: CALayer {
    var viewport = Viewport() { didSet { relayout() } }
    var dotColor: CGColor = CGColor(gray: 0.5, alpha: 0.5) {
        didSet {
            dot.backgroundColor = dotColor
            lines.strokeColor = dotColor.copy(alpha: dotColor.alpha * 0.35)
        }
    }
    /// S-058: Punkte, Linien, Karo oder leer. Linien und Karo sind ein Pfad, der beim
    /// Verschieben neu berechnet wird (wenige Dutzend Linien, das kostet kaum etwas).
    var pattern: BoardPattern = .dots { didSet { if oldValue != pattern { relayout() } } }
    private let lines = CAShapeLayer()

    private let columns = CAReplicatorLayer()
    private let rows = CAReplicatorLayer()
    private let dot = CALayer()
    static let dotSize = 2.0

    override init() {
        super.init()
        anchorPoint = .zero
        masksToBounds = true
        for layer in [columns, rows, dot] as [CALayer] {
            layer.anchorPoint = .zero
            layer.actions = ["position": NSNull(), "bounds": NSNull(), "instanceTransform": NSNull(),
                             "instanceCount": NSNull(), "hidden": NSNull(), "backgroundColor": NSNull()]
        }
        dot.bounds = CGRect(x: 0, y: 0, width: Self.dotSize, height: Self.dotSize)
        dot.cornerRadius = Self.dotSize / 2
        dot.backgroundColor = dotColor
        rows.addSublayer(dot)
        columns.addSublayer(rows)
        addSublayer(columns)
        lines.anchorPoint = .zero
        lines.fillColor = nil
        lines.lineWidth = 1
        lines.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull(), "strokeColor": NSNull()]
        addSublayer(lines)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
    override func action(forKey event: String) -> (any CAAction)? { nil }

    override func layoutSublayers() {
        super.layoutSublayers()
        relayout()
    }

    private func relayout() {
        let zoom = viewport.zoom
        let size = bounds.size
        // UX 1: unter 25 % kein Raster, es würde flimmern.
        let hidden = zoom < 0.25 || size.width < 1 || pattern == .plain
        columns.isHidden = hidden || pattern != .dots
        lines.isHidden = hidden || pattern == .dots
        guard !hidden else { return }
        if pattern != .dots {
            relayoutLines(zoom: zoom, size: size)
            return
        }
        var spacing = 24.0
        while spacing * zoom < 16 { spacing *= 2 }
        let step = spacing * zoom
        let origin = viewport.viewPoint(fromCanvas: .zero, viewSize: size)
        func offset(_ v: Double) -> Double {
            var o = fmod(v, step)
            if o > 0 { o -= step }
            return o
        }
        columns.instanceCount = Int(ceil(Double(size.width) / step)) + 2
        columns.instanceTransform = CATransform3DMakeTranslation(step, 0, 0)
        rows.instanceCount = Int(ceil(Double(size.height) / step)) + 2
        rows.instanceTransform = CATransform3DMakeTranslation(0, step, 0)
        dot.position = CGPoint(x: offset(Double(origin.x)) - Self.dotSize / 2,
                               y: offset(Double(origin.y)) - Self.dotSize / 2)
    }

    /// Linien (waagerecht, wie liniertes Papier) oder Karo (waagerecht und senkrecht).
    private func relayoutLines(zoom: Double, size: CGSize) {
        var spacing = pattern == .lines ? 32.0 : 24.0
        while spacing * zoom < 16 { spacing *= 2 }
        let step = spacing * zoom
        let origin = viewport.viewPoint(fromCanvas: .zero, viewSize: size)
        func start(_ v: Double) -> Double {
            var o = fmod(v, step)
            if o > 0 { o -= step }
            return o
        }
        lines.frame = bounds
        let path = CGMutablePath()
        var y = start(Double(origin.y))
        while y <= Double(size.height) {
            let py = (y.rounded() + 0.5)
            path.move(to: CGPoint(x: 0, y: py))
            path.addLine(to: CGPoint(x: size.width, y: py))
            y += step
        }
        if pattern == .grid {
            var x = start(Double(origin.x))
            while x <= Double(size.width) {
                let px = (x.rounded() + 0.5)
                path.move(to: CGPoint(x: px, y: 0))
                path.addLine(to: CGPoint(x: px, y: size.height))
                x += step
            }
        }
        lines.path = path
    }
}
