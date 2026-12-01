import AppKit
import UniformTypeIdentifiers
import PinnwerkKit

/// Bild- und Linkkarten auf der Fläche (S-015 bis S-020): Ziehen, Einsetzen, Dateiauswahl,
/// Linkkarten anlegen und öffnen. Kein Netzwerk: Bilder kommen nur aus Dateien und der
/// Zwischenablage, Links werden nur an den Standardbrowser übergeben.
extension BoardCanvasView: NSMenuItemValidation {
    static let jpegType = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
    static let heicType = NSPasteboard.PasteboardType(UTType.heic.identifier)
    /// Den Titel einer Seite liefern Browser beim Ziehen mit. Er wird nur übernommen, nie abgerufen.
    static let urlNameType = NSPasteboard.PasteboardType("public.url-name")
    private static let imageDataTypes: [NSPasteboard.PasteboardType] = [.png, jpegType, heicType, .tiff]

    // MARK: Karten anlegen

    /// Legt eine fertige Karte vorne auf das aktuelle Board.
    func insertCard(_ card: Card) {
        guard let board, let context = board.modelContext else { return }
        card.zIndex = CardGeometry.frontZ(items)
        context.insert(card)
        card.board = board
        addLayer(for: card)
        model?.scheduleSave()
    }

    /// Flächenpunkt in der Mitte des sichtbaren Bereichs.
    var visibleCenter: CGPoint {
        viewport.canvasPoint(fromView: CGPoint(x: bounds.midX, y: bounds.midY), viewSize: bounds.size)
    }

    /// S-018: Linkkarte. `point` ist die linke obere Ecke, ohne Punkt liegt sie in der Mitte.
    @discardableResult
    func createLinkCard(url: URL, title: String = "", at point: CGPoint? = nil, actionName: String = "Link hinzufügen") -> Card? {
        guard board != nil else { return nil }
        // Spotify-Links werden gleich eine Spotify-Karte (S-049).
        let size = SpotifyLink.uri(for: url.absoluteString) != nil ? MediaCardLayout.size : CardGeometry.linkCardSize
        let origin = point ?? CGPoint(x: visibleCenter.x - size.width / 2, y: visibleCenter.y - size.height / 2)
        let card = Card(kind: .link, x: origin.x, y: origin.y, width: size.width, height: size.height)
        card.linkURL = url.absoluteString
        card.linkTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        insertCard(card)
        selection = [card.uid]
        updateAccessibility()
        registerCreated([card.uid], name: actionName)
        announce("Link hinzugefügt")
        // S-047: Vorschau gleich beim Hinzufügen holen, nur für diese eine Adresse.
        loadPreview(card.uid)
        return card
    }

    /// S-019: Adresse und Titel einer Linkkarte ändern (Sheet „Link bearbeiten“).
    func updateLink(_ id: UUID, url: URL, title: String) {
        guard let card = cards[id], card.kind == .link else { return }
        let changed = card.linkURL != url.absoluteString
        if changed { model?.player.cardRemoved(id) }
        perform("Link bearbeiten", on: [id]) {
            card.linkURL = url.absoluteString
            card.linkTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            card.modifiedAt = .now
            var r = rect(of: card)
            if changed {
                // Neue Adresse: alte Vorschau und alter Künstler gelten nicht mehr.
                card.imageFile = ""
                card.artist = ""
                card.duration = 0
                let size = card.spotifyURI != nil ? MediaCardLayout.size : CardGeometry.linkCardSize
                if !isInColumn(card) { r.size.width = size.width }
                r.size.height = size.height
            }
            setRect(of: card, to: r)
        }
        accessibilityCache = nil
        if changed { loadPreview(id) }
    }

    func editLinkAddress(_ id: UUID) {
        guard let card = cards[id], card.kind == .link else { return }
        model?.linkSheet = LinkSheetRequest(editing: id, address: card.linkURL, title: card.linkTitle)
    }

    /// Die einzige ausgewählte Linkkarte, für ⌘O und das Menü.
    var selectedLink: UUID? {
        guard selection.count == 1, let id = selection.first, cards[id]?.kind == .link else { return nil }
        return id
    }

    /// S-020: im Standardbrowser öffnen. Nur geprüfte http-, https- und mailto-Adressen.
    func openLink(_ id: UUID) {
        guard let card = cards[id], card.kind == .link, let url = LinkAddress.strict(card.linkURL) else { return }
        openURL(url)
    }

    func revealImage(_ id: UUID) {
        guard let card = cards[id], card.kind == .image, let store = model?.images, store.exists(card.imageFile) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL(card.imageFile)])
    }

    /// S-015: Bilddateien kopieren (im Hintergrund) und als Karten ab `point` anlegen.
    /// Gibt die neuen Karten zurück; Dateien, die keine Bilder sind, ergeben einen Hinweis.
    @discardableResult
    func importImages(_ urls: [URL], at point: CGPoint?, actionName: String = "Bild hinzufügen") async -> [Card] {
        guard let store = model?.images, board != nil else { return [] }
        let results = await Task.detached(priority: .userInitiated) {
            urls.map { url in (url.lastPathComponent, try? store.importFile(at: url)) }
        }.value
        let imported = results.compactMap { name, item in item.map { (name, $0) } }
        let rejected = results.count - imported.count
        if rejected > 0 {
            model?.showNotice(rejected == 1 ? "Diese Datei ist kein unterstütztes Bild."
                              : "\(rejected) Dateien sind keine unterstützten Bilder.")
        }
        return createImageCards(imported, at: point, actionName: actionName)
    }

    /// S-016: Bilddaten aus der Zwischenablage oder einem Ziehen aus einer App.
    @discardableResult
    func importImageData(_ data: Data, at point: CGPoint?, actionName: String = "Bild hinzufügen") async -> Card? {
        guard let store = model?.images, board != nil else { return nil }
        let item = await Task.detached(priority: .userInitiated) { try? store.importData(data) }.value
        guard let item else { return nil }
        return createImageCards([("Eingesetztes Bild", item)], at: point, actionName: actionName).first
    }

    private func createImageCards(_ items: [(String, ImageStore.Imported)], at point: CGPoint?, actionName: String) -> [Card] {
        guard !items.isEmpty else { return [] }
        var created: [Card] = []
        for (index, (name, item)) in items.enumerated() {
            let size = ImageStore.cardSize(pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight)
            // Abgelegt wird mittig unter dem Zeiger, ohne Punkt mittig im sichtbaren Bereich.
            let center = point ?? visibleCenter
            let origin = CardGeometry.cascaded(CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), index: index)
            let card = Card(kind: .image, x: origin.x, y: origin.y, width: size.width, height: size.height)
            card.imageFile = item.fileName
            card.text = name
            insertCard(card)
            created.append(card)
        }
        selection = Set(created.map(\.uid))
        updateAccessibility()
        registerCreated(created.map(\.uid), name: actionName)
        announce(created.count == 1 ? "Bild hinzugefügt" : "\(created.count) Bilder hinzugefügt")
        return created
    }

    /// „Bild hinzufügen …“: die Dateiauswahl des Systems, mehrere Bilder erlaubt.
    func chooseImages(at point: CGPoint? = nil) {
        guard board != nil, let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Hinzufügen"
        panel.message = "Wähle Bilder für das Board „\(board?.name ?? "")“."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in _ = await self?.importImages(urls, at: point) }
        }
    }

    // MARK: Zwischenablage und Ziehen

    /// Kann die Fläche etwas aus dieser Zwischenablage aufnehmen?
    func canInsert(from pasteboard: NSPasteboard) -> Bool {
        guard board != nil, let types = pasteboard.types else { return false }
        return types.contains(Self.cardsType) || types.contains(.fileURL) || types.contains(.URL) || types.contains(.string)
            || Self.imageDataTypes.contains(where: types.contains)
    }

    /// Fügt den Inhalt einer Zwischenablage ein: Bilddateien und Bilddaten werden Bildkarten,
    /// vollständige Web-Adressen Linkkarten, anderer Text eine Textkarte. `point` ist die
    /// Stelle auf der Fläche (Ablagestelle oder Mitte).
    /// `paste`: Der Schritt heißt „Einsetzen“ (⌘V); beim Ziehen „Bild hinzufügen“ bzw. „Link hinzufügen“.
    @discardableResult
    func insertContents(of pasteboard: NSPasteboard, at point: CGPoint, paste: Bool = true, plain: Bool = false) async -> Bool {
        guard board != nil else { return false }
        // 0. Karten aus Pinnwerk (S-023), auch aus einem anderen Board
        if let data = pasteboard.data(forType: Self.cardsType), let payload = CardClipboard.decode(data) {
            return !(await insertCards(payload, at: point, name: "Einsetzen")).isEmpty
        }
        let imageName = paste ? "Einsetzen" : "Bild hinzufügen"
        let linkName = paste ? "Einsetzen" : "Link hinzufügen"
        // 1. Dateien aus dem Finder
        let files = (pasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty {
            // Audiodateien werden Audiokarten (S-048), alles andere versucht es als Bild.
            let sounds = files.filter(AudioStore.isSupportedAudio)
            let pictures = files.filter { !AudioStore.isSupportedAudio($0) }
            // Bilder liegen an der Ablagestelle, Audiokarten darunter, damit nichts überdeckt wird.
            var below = point
            var added = false
            if !pictures.isEmpty {
                let images = await importImages(pictures, at: point, actionName: imageName)
                if let bottom = images.map({ $0.y + $0.height }).max() {
                    below = CGPoint(x: point.x, y: bottom + 24 + MediaCardLayout.size.height / 2)
                }
                added = !images.isEmpty
            }
            if !sounds.isEmpty {
                added = !(await importAudio(sounds, at: below, actionName: paste ? "Einsetzen" : "Audio hinzufügen")).isEmpty || added
            }
            return added
        }
        // 2. Bilddaten (Bildschirmfoto, Bild aus dem Browser oder einer anderen App)
        for type in Self.imageDataTypes {
            if let data = pasteboard.data(forType: type), await importImageData(data, at: point, actionName: imageName) != nil { return true }
        }
        // 3. Web-Adresse: nur vollständige Adressen mit http, https oder mailto
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]) ?? []
        let title = pasteboard.string(forType: Self.urlNameType) ?? ""
        let size = CardGeometry.linkCardSize
        let linkOrigin = CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        if let url = urls.lazy.compactMap({ LinkAddress.strict($0.absoluteString) }).first {
            return createLinkCard(url: url, title: title, at: linkOrigin, actionName: linkName) != nil
        }
        guard let text = pasteboard.string(forType: .string), !CardGeometry.isEmptyText(text) else { return false }
        // Die Spotify-App gibt beim Kopieren manchmal „spotify:track:…“ heraus (S-049).
        if let url = SpotifyLink.webURL(fromURI: text) {
            return createLinkCard(url: url, at: CGPoint(x: point.x - MediaCardLayout.size.width / 2, y: point.y - MediaCardLayout.size.height / 2),
                                  actionName: linkName) != nil
        }
        if let url = LinkAddress.strict(text) {
            return createLinkCard(url: url, title: title, at: linkOrigin, actionName: linkName) != nil
        }
        // 4. Mehrzeiliger Text wird je nach Inhalt Aufgabenliste, Linkkarten oder Tabelle (S-062).
        if !plain, insertSmartText(text, at: point, name: paste ? "Einsetzen" : "Text hinzufügen") { return true }
        // 5. Anderer Text wird eine Textkarte.
        let card = Card(kind: .text, x: point.x - 110, y: point.y - 30, width: CardGeometry.textCardSize.width, height: 60)
        card.text = text
        card.height = CardEditor.height(for: text, width: card.width) + 2 * CardLayer.textInset.height
        insertCard(card)
        selection = [card.uid]
        updateAccessibility()
        registerCreated([card.uid], name: paste ? "Einsetzen" : "Text hinzufügen")
        return true
    }

    /// S-016: ⌘V und Bearbeiten > Einsetzen. Während des Tippens setzt der Textbereich selbst ein.
    @objc func paste(_ sender: Any?) {
        let center = visibleCenter
        Task { _ = await insertContents(of: .general, at: center) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(paste(_:)) || item.action == #selector(pasteAsText(_:)) { return canInsert(from: .general) }
        switch item.action {
        case #selector(delete(_:)), #selector(copy(_:)), #selector(cut(_:)), #selector(duplicate(_:)):
            return !selection.isEmpty && editingID == nil
        case #selector(selectAll(_:)):
            return !cards.isEmpty
        default:
            break
        }
        return true
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let ok = canInsert(from: sender.draggingPasteboard)
        showDropHighlight(ok)
        return ok ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        canInsert(from: sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        showDropHighlight(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        showDropHighlight(false)
        let p = viewport.canvasPoint(fromView: convert(sender.draggingLocation, from: nil), viewSize: bounds.size)
        let pasteboard = sender.draggingPasteboard
        guard canInsert(from: pasteboard) else { return false }
        window?.makeFirstResponder(self)
        // Aus der Werkzeugleiste oder dem Fach „Unsortiert“ (S-031, S-036).
        if let text = pasteboard.string(forType: .string), handleInternalDrop(text, at: p) { return true }
        Task { _ = await insertContents(of: pasteboard, at: p, paste: false) }
        return true
    }

    /// Ein Rahmen in der Akzentfarbe zeigt: Hier kann man loslassen.
    private func showDropHighlight(_ on: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if on {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                dropHighlight.strokeColor = NSColor.controlAccentColor.cgColor
            }
            dropHighlight.frame = bounds
            dropHighlight.path = CGPath(roundedRect: bounds.insetBy(dx: 4, dy: 4), cornerWidth: 8, cornerHeight: 8, transform: nil)
            dropHighlight.zPosition = 1_000_000
        }
        dropHighlight.isHidden = !on
        CATransaction.commit()
    }
}
