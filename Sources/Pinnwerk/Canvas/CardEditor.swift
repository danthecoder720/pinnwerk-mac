import AppKit
import PinnwerkKit

/// Der Textbereich einer Textkarte im Modus Bearbeiten. Er liegt genau über der Karte
/// und wird mit der Fläche gezoomt: Der innere Bereich rechnet in Flächenpunkten,
/// AppKit skaliert ihn über `bounds` auf die Zoomstufe. So bleibt der Text scharf.
final class CardEditor: NSView, NSTextViewDelegate {
    private let scroll = NSScrollView()
    private let textView: NSTextView
    private let onChange: (String) -> Void
    private let onEnd: () -> Void
    /// Eigener Verlauf fürs Tippen: ⌘Z widerruft beim Bearbeiten Tipp für Tipp. Nach dem
    /// Bearbeiten bleibt im Fenster nur ein Schritt „Bearbeiten“ (S-022).
    private let typingUndo = UndoManager()

    /// Abstand des Textes zum Rand des Editors (Flächenpunkte).
    var inset = CardLayer.textInset
    /// Tasten mit eigener Bedeutung (Mindmap: Tab, Return). true = erledigt.
    var onCommand: ((Selector) -> Bool)?

    init(text: String, textColor: NSColor = .labelColor, font: NSFont = .systemFont(ofSize: CardLayer.fontSize),
         alignment: NSTextAlignment = .natural, onChange: @escaping (String) -> Void, onEnd: @escaping () -> Void) {
        self.onChange = onChange
        self.onEnd = onEnd
        textView = NSTextView(frame: .zero)
        super.init(frame: .zero)
        textView.string = text
        textView.font = font
        textView.alignment = alignment
        textView.textColor = textColor
        textView.insertionPointColor = textColor
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.delegate = self
        textView.setAccessibilityLabel("Text der Karte")
        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func undoManager(for view: NSTextView) -> UndoManager? { typingUndo }

    /// Um wie viel eine Zeile fester Höhe den Text tiefer setzt als mittig (der Zwischenraum liegt oben).
    static func textShift(lineHeight: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: CardLayer.fontSize)
        return (lineHeight - (font.ascender - font.descender + font.leading)) / 2
    }

    /// Feste Zeilenhöhe: In einer Aufgabenliste steht jede Zeile neben ihrem Kreis. Ohne
    /// `baselineOffset`, denn der verkürzt unter TextKit 2 die Zeilen; den Versatz nach oben
    /// übernimmt die Lage des Editors (`textShift`).
    func setLineHeight(_ height: CGFloat) {
        let font = textView.font ?? .systemFont(ofSize: CardLayer.fontSize)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textView.textColor ?? .labelColor,
                                                          .paragraphStyle: style]
        textView.defaultParagraphStyle = style
        textView.typingAttributes = attributes
        textView.textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: textView.textStorage?.length ?? 0))
    }

    override var isFlipped: Bool { true }

    /// `viewRect`: die Karte in Fensterpunkten. `canvasSize`: die Karte in Flächenpunkten.
    func place(viewRect: CGRect, canvasSize: CGSize) {
        frame = viewRect
        bounds = CGRect(origin: .zero, size: canvasSize)
        scroll.frame = CGRect(origin: .zero, size: canvasSize).insetBy(dx: inset.width, dy: inset.height)
        textView.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.frame.size.width = scroll.contentSize.width
    }

    /// Neues Board: Der vorgeschlagene Name ist markiert, Tippen ersetzt ihn.
    func selectAllText() { textView.selectAll(nil) }

    func focus() {
        window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
    }

    func textDidChange(_ notification: Notification) { onChange(textView.string) }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if onCommand?(selector) == true { return true }
        if selector == #selector(cancelOperation(_:)) {
            onEnd()
            return true
        }
        return false
    }

    /// Höhe, die ein Text bei gegebener Kartenbreite braucht (Flächenpunkte, ohne Ränder).
    static func height(for text: String, width: Double, font: NSFont = .systemFont(ofSize: CardLayer.fontSize)) -> Double {
        let w = max(width - 2 * Double(CardLayer.textInset.width), 1)
        let s = NSAttributedString(string: text.isEmpty ? " " : text + (text.hasSuffix("\n") ? " " : ""),
                                   attributes: [.font: font])
        let r = s.boundingRect(with: NSSize(width: w, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(Double(r.height)) + 2
    }
}
