import AppKit
import QuartzCore
import PinnwerkKit

/// Ein Pfeil zwischen zwei Karten (S-041) als Core-Animation-Ebene in der Welt-Ebene.
/// Linie und Spitze sind ein einziger gefüllter Pfad (ArrowGeometry.path). Pfeile liegen
/// unter allen Karten (zPosition −1), damit sie nie Text verdecken.
nonisolated final class ArrowLayer: CALayer {
    let uid: UUID
    var color: CardColor? { didSet { if oldValue != color { restyle() } } }
    var isSelected = false { didSet { if oldValue != isSelected { restyle(); relayout() } } }
    var isActive = true { didSet { if oldValue != isActive && isSelected { restyle() } } }
    private var appearance: NSAppearance?
    /// Ausgewählt: ein heller Saum in der Akzentfarbe um Linie und Spitze; der Pfeil behält
    /// seine eigene Farbe, damit man auch einen blauen Pfeil als ausgewählt erkennt.
    private let halo = CAShapeLayer()
    /// Linie und Spitze, über dem Saum.
    private let line = CAShapeLayer()
    private(set) var start = CGPoint.zero
    private(set) var end = CGPoint.zero
    /// Die Strecke ohne Spitze, für das Anklicken.
    var segment: (CGPoint, CGPoint)? { isHidden ? nil : (start, end) }

    init(uid: UUID) {
        self.uid = uid
        super.init()
        anchorPoint = .zero
        zPosition = -1
        line.strokeColor = nil
        line.actions = ["path": NSNull(), "fillColor": NSNull()]
        halo.fillColor = nil
        halo.lineWidth = 7
        halo.lineJoin = .round
        halo.isHidden = true
        halo.actions = ["path": NSNull(), "hidden": NSNull(), "strokeColor": NSNull()]
        addSublayer(halo)
        addSublayer(line)
    }

    override init(layer: Any) {
        uid = (layer as? ArrowLayer)?.uid ?? UUID()
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
    override func action(forKey event: String) -> (any CAAction)? { nil }

    /// Neue Enden; nil versteckt den Pfeil (eine Karte liegt woanders oder sie überlappen sich).
    func update(start: CGPoint?, end: CGPoint?) {
        guard let start, let end else {
            isHidden = true
            return
        }
        isHidden = false
        guard start != self.start || end != self.end || line.path == nil else { return }
        self.start = start
        self.end = end
        relayout()
    }

    private func relayout() {
        let width = ArrowGeometry.lineWidth + (isSelected ? 1 : 0)
        line.path = ArrowGeometry.path(from: start, to: end, lineWidth: width,
                                       headLength: ArrowGeometry.headLength + (isSelected ? 2 : 0))
        halo.path = line.path
        halo.isHidden = !isSelected
    }

    func apply(appearance: NSAppearance) {
        guard appearance.name != self.appearance?.name else { return }
        self.appearance = appearance
        restyle()
    }

    private func restyle() {
        (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            line.fillColor = CardPalette.ink(color).cgColor
            halo.strokeColor = (isActive ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).withAlphaComponent(0.35).cgColor
        }
    }
}
