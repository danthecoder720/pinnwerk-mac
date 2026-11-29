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
    /// Nur bei Bildkarten: das Bild, randlos in die Karte eingepasst.
    private var imageLayer: CALayer?

    /// Was die Karte zeigt. Text- und Linkkarten zeichnen ihn, Bildkarten zeigen ihr Bild.
    private(set) var content: CardContent = .text("")
    /// Bildkarten: Dateiname und die geladene bzw. angefragte Auflösung (S-017).
    var imageFile = ""
    private(set) var loadedStep = 0
    var requestedStep = 0

    var isSelected = false { didSet { if oldValue != isSelected { restyle() } } }
    /// Hat die Fläche den Fokus? Sonst ist die Auswahl grau statt in der Akzentfarbe.
    var isActive = true { didSet { if oldValue != isActive && isSelected { restyle() } } }
    var isEditing = false {
        didSet {
            textLayer.isHidden = isEditing || content == .image(missing: false)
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
    }

    override init(layer: Any) {
        let other = layer as? CardLayer
        uid = other?.uid ?? UUID()
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    /// Keine eingebauten Animationen: Die Karte folgt dem Zeiger ohne Verzögerung.
    override func action(forKey event: String) -> (any CAAction)? { nil }

    func setContent(_ content: CardContent) {
        guard content != self.content else { return }
        self.content = content
        textLayer.content = content
        textLayer.isHidden = isEditing || content == .image(missing: false)
        textLayer.frame = textFrame
        textLayer.setNeedsDisplay()
        if case .image = content {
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
                imageLayer?.frame = bounds
            }
            if content == .image(missing: true) { setImage(nil, step: 0) }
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
        return bounds.insetBy(dx: Self.textInset.width, dy: Self.textInset.height)
    }

    func update(frame rect: CGRect) {
        frame = rect
        shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.cornerRadius,
                            cornerHeight: Self.cornerRadius, transform: nil)
        textLayer.frame = textFrame
        imageLayer?.frame = bounds
        layoutHandle()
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
        appearance.performAsCurrentDrawingAppearance {
            backgroundColor = NSColor.controlBackgroundColor.cgColor
            if isSelected || isEditing {
                borderColor = (isActive || isEditing ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
                borderWidth = 2 / zoom
            } else {
                borderColor = (highContrast ? NSColor.labelColor : NSColor.separatorColor).cgColor
                borderWidth = (highContrast ? 1.5 : 1) / zoom
            }
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            shadowColor = NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08).cgColor
            shadowRadius = (isEditing ? 8 : 3) / zoom
            shadowOffset = CGSize(width: 0, height: (isEditing ? 3 : 1) / zoom)
            handleLayer.fillColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).cgColor
        }
        handleLayer.isHidden = !isSelected || isEditing
    }

    /// Griff unten rechts: drei kurze Diagonalen in der Akzentfarbe.
    private func layoutHandle() {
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
                    .font: NSFont.systemFont(ofSize: CardLayer.fontSize),
                    .foregroundColor: NSColor.labelColor,
                ])
                string.draw(with: bounds, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            case .link(let title, let domain):
                drawLink(title: title, domain: domain)
            case .image(let missing):
                if missing { drawMissingImage() }
            }
        }
        NSGraphicsContext.current = previous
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
            .foregroundColor: NSColor.labelColor,
        ]).draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let used = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: CardLayer.fontSize, weight: .semibold),
        ]).boundingRect(with: titleRect.size, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]).height
        let domainRect = CGRect(x: x, y: min(ceil(used) + 2, bounds.height - domainHeight), width: width, height: domainHeight)
        NSAttributedString(string: domain, attributes: [
            .font: domainFont,
            .foregroundColor: NSColor.secondaryLabelColor,
        ]).draw(with: domainRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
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

/// Was eine Karte zeigt, fertig aufbereitet für das Zeichnen.
nonisolated enum CardContent: Equatable, Sendable {
    case text(String)
    case link(title: String, domain: String)
    case image(missing: Bool)
}

/// Das dezente Punktraster der Fläche (S-005). Ohne Zeichnen: Ein einziger Punkt wird von
/// zwei CAReplicatorLayern auf der Grafikkarte vervielfältigt. Pro Bild ändern sich nur
/// Abstand, Anzahl und Versatz (S-014).
nonisolated final class DotGridLayer: CALayer {
    var viewport = Viewport() { didSet { relayout() } }
    var dotColor: CGColor = CGColor(gray: 0.5, alpha: 0.5) { didSet { dot.backgroundColor = dotColor } }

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
        columns.isHidden = zoom < 0.25 || size.width < 1
        guard !columns.isHidden else { return }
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
}
