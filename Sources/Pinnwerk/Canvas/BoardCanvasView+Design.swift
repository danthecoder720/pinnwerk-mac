import AppKit
import SwiftUI
import PinnwerkKit

// Gestalten (S-058 bis S-061): Hintergrund der Fläche, Sticker, Formen, Schriftarten.

extension BoardCanvasView {
    // MARK: Sticker (S-059)

    /// Neuer Sticker. `choose`: danach gleich die Emoji-Auswahl öffnen.
    @discardableResult
    func createSticker(_ emoji: String, at point: CGPoint? = nil, choose: Bool = false) -> Card? {
        guard board != nil else { return nil }
        if editingID != nil { endEditing() }
        let center = point ?? visibleCenter
        let size = StickerSet.defaultSize
        let card = Card(kind: .sticker, x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        card.text = StickerSet.clean(emoji)
        insertCard(card)
        selection = [card.uid]
        updateAccessibility()
        registerCreated([card.uid], name: "Neuer Sticker")
        announce("Sticker \(card.text) angelegt")
        if choose { showStickerPicker(for: card.uid) }
        return card
    }

    func setSticker(_ id: UUID, _ emoji: String) {
        let clean = StickerSet.clean(emoji)
        guard let card = cards[id], card.kind == .sticker, card.text != clean else { return }
        perform("Sticker ändern", on: [id]) {
            card.text = clean
            card.modifiedAt = .now
            refreshLayer(card)
        }
        model?.scheduleSave()
        accessibilityCache = nil
    }

    /// Emoji-Auswahl als Popover an der Karte.
    func showStickerPicker(for id: UUID) {
        guard let card = cards[id], bounds.width > 0 else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        let picker = StickerPicker(current: card.text) { [weak self, weak popover] emoji in
            self?.setSticker(id, emoji)
            popover?.performClose(nil)
        }
        popover.contentViewController = NSHostingController(rootView: picker)
        let r = viewport.viewRect(fromCanvas: rect(of: card), viewSize: bounds.size)
        stickerPopover = popover
        popover.show(relativeTo: r.intersection(bounds).isNull ? CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1) : r,
                     of: self, preferredEdge: .maxX)
    }

    @objc func stickerMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { showStickerPicker(for: id) }
    }

    // MARK: Formen (S-060)

    @discardableResult
    func createShape(_ shape: ShapeKind, at point: CGPoint? = nil, edit: Bool = true) -> Card? {
        guard board != nil else { return nil }
        if editingID != nil { endEditing() }
        let center = point ?? visibleCenter
        let size = shape.defaultSize
        let card = Card(kind: .shape, x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        card.shape = shape.rawValue
        card.color = (model?.lastShapeColor ?? .sky).rawValue
        insertCard(card)
        selection = [card.uid]
        model?.lastShape = shape
        updateAccessibility()
        if edit {
            editBeforeForNew([card.uid])
            beginEditing(card.uid)
        } else {
            registerCreated([card.uid], name: "Neue Form")
        }
        return card
    }

    /// Form der ausgewählten Formkarten ändern.
    func setShape(_ shape: ShapeKind) {
        let ids = selection.filter { cards[$0]?.kind == .shape && cards[$0]?.shape != shape.rawValue }
        guard !ids.isEmpty else { return }
        perform("Form ändern", on: ids) {
            for id in ids {
                guard let card = cards[id] else { continue }
                card.shape = shape.rawValue
                card.modifiedAt = .now
                refreshLayer(card)
            }
        }
        model?.lastShape = shape
        model?.scheduleSave()
        accessibilityCache = nil
    }

    func shapeMenu(current card: Card?) -> NSMenu {
        let menu = NSMenu()
        for shape in ShapeKind.allCases {
            let item = menu.addItem(withTitle: shape.title, action: #selector(shapeMenuItem(_:)), keyEquivalent: "")
            item.representedObject = shape.rawValue
            item.state = card.map { ShapeKind.named($0.shape) == shape } == true ? .on : .off
            item.target = self
        }
        return menu
    }

    @objc func shapeMenuItem(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let shape = ShapeKind(rawValue: raw) { setShape(shape) }
    }

    // MARK: Schriftarten (S-061)

    /// Karten der Auswahl, die eine eigene Schrift haben können.
    var fontableSelection: Set<UUID> {
        selection.filter { id in cards[id].map { CardFont.applies(to: $0.kind) } ?? false }
    }

    /// Die gemeinsame Schrift der Auswahl, sonst nil.
    var selectionFont: CardFont? {
        let fonts = Set(fontableSelection.compactMap { cards[$0]?.font })
        return fonts.count == 1 ? fonts.first.map(CardFont.named) : nil
    }

    func setFont(_ font: CardFont) {
        let ids = fontableSelection.filter { cards[$0]?.font != font.rawValue }
        guard !ids.isEmpty else { return }
        if editingID != nil { endEditing() }
        perform("Schrift ändern", on: ids) {
            for id in ids {
                guard let card = cards[id] else { continue }
                card.font = font.rawValue
                card.modifiedAt = .now
                // Ein Text, der in der neuen Schrift mehr Platz braucht, lässt seine Karte wachsen.
                if card.kind == .text, card.columnUID == nil {
                    let needed = CardEditor.height(for: card.text, width: card.width, font: CardFonts.font(font)) + 2 * CardLayer.textInset.height
                    if needed > card.height { card.height = needed }
                }
                refreshLayer(card)
            }
        }
        model?.scheduleSave()
        announce("Schrift \(font.title)")
    }

    func fontMenu() -> NSMenu {
        let menu = NSMenu()
        let current = selectionFont
        for font in CardFont.allCases {
            let item = menu.addItem(withTitle: font.title, action: #selector(fontMenuItem(_:)), keyEquivalent: "")
            item.representedObject = font.rawValue
            item.state = current == font ? .on : .off
            item.target = self
        }
        return menu
    }

    @objc func fontMenuItem(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let font = CardFont(rawValue: raw) { setFont(font) }
    }
}

/// Auswahl eines Emojis für einen Sticker: häufige Emojis und ein Feld für jedes andere
/// (dort öffnet ⌃⌘Leertaste die Emoji-Übersicht des Systems).
struct StickerPicker: View {
    let current: String
    let choose: (String) -> Void
    @State private var custom = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: Space.xs), count: 8), spacing: Space.xs) {
                ForEach(StickerSet.all, id: \.self) { emoji in
                    Button { choose(emoji) } label: {
                        Text(emoji)
                            .font(.system(size: 24))
                            .frame(width: 36, height: 36)
                            .background(emoji == current ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: Space.sm))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Emoji \(emoji)")
                }
            }
            HStack(spacing: Space.sm) {
                TextField("Anderes Emoji", text: $custom)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if !custom.isEmpty { choose(custom) } }
                    .help("Ein Emoji eintippen oder mit ⌃⌘Leertaste aus der Übersicht wählen")
                Button("Übernehmen") { choose(custom) }
                    .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Space.lg)
        .frame(width: 8 * 36 + 7 * Space.xs + 2 * Space.lg)
    }
}

// MARK: Hintergrund (S-058)

extension BoardCanvasView {
    /// Muster, Farbe und Bild des gezeigten Boards übernehmen. Aufrufen nach jeder Änderung.
    func applyBackground() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grid.pattern = BoardPattern.named(board?.background ?? "")
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = CardPalette.boardBackground(CardColor.named(board?.backgroundColor ?? "")).cgColor
        }
        // Im Dunkelmodus etwas gedämpft, damit helle Fotos nicht blenden und Karten lesbar bleiben.
        backgroundImageLayer.opacity = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.7 : 1
        CATransaction.commit()
        let file = board?.backgroundImage ?? ""
        guard file != backgroundImageFile else { return }
        backgroundImageFile = file
        guard !file.isEmpty, let images = model?.images else {
            backgroundImageLayer.contents = nil
            backgroundImageLayer.isHidden = true
            return
        }
        // Groß genug für einen großen Bildschirm, geladen im Hintergrund.
        Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { images.image(file, maxPixels: 3000) }.value
            guard let self, self.backgroundImageFile == file else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.backgroundImageLayer.contents = image
            self.backgroundImageLayer.isHidden = image == nil
            CATransaction.commit()
        }
    }

    /// Für den Selbsttest: liegt ein Bild im Hintergrund, welches Muster gilt.
    var backgroundImageShown: Bool { !backgroundImageLayer.isHidden && backgroundImageLayer.contents != nil }
    var backgroundPattern: BoardPattern { grid.pattern }
}
