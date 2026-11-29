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

    var isSelected = false { didSet { if oldValue != isSelected { restyle() } } }
    var isEditing = false { didSet { textLayer.isHidden = isEditing; restyle() } }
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

    func update(frame rect: CGRect, text: String) {
        frame = rect
        shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.cornerRadius,
                            cornerHeight: Self.cornerRadius, transform: nil)
        textLayer.frame = bounds.insetBy(dx: Self.textInset.width, dy: Self.textInset.height)
        if textLayer.text != text {
            textLayer.text = text
            textLayer.setNeedsDisplay()
        }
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
                borderColor = NSColor.controlAccentColor.cgColor
                borderWidth = 2 / zoom
            } else {
                borderColor = (highContrast ? NSColor.labelColor : NSColor.separatorColor).cgColor
                borderWidth = (highContrast ? 1.5 : 1) / zoom
            }
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            shadowColor = NSColor.black.withAlphaComponent(dark ? 0.35 : 0.08).cgColor
            shadowRadius = (isEditing ? 8 : 3) / zoom
            shadowOffset = CGSize(width: 0, height: (isEditing ? 3 : 1) / zoom)
            handleLayer.fillColor = NSColor.controlAccentColor.cgColor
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
    var text = ""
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
        text = other?.text ?? ""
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
            let string = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: CardLayer.fontSize),
                .foregroundColor: NSColor.labelColor,
            ])
            string.draw(with: bounds, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        NSGraphicsContext.current = previous
    }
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
