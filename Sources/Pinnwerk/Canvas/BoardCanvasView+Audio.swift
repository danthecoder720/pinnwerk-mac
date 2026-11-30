import AVFoundation
import AppKit
import PinnwerkKit

/// Linkvorschau, Audiokarten und Spotify-Karten auf der Fläche (Phase 10c, S-047 bis S-049).
extension BoardCanvasView {
    // MARK: Was die Karte zeigt

    /// Inhalt einer Audiokarte oder Spotify-Karte; nil für alle anderen Karten.
    func mediaContent(of card: Card) -> CardContent? {
        let mine = model?.player.state.flatMap { $0.card == card.uid ? $0 : nil }
        let cover = !card.imageFile.isEmpty && (model?.images.exists(card.imageFile) ?? false)
        if card.kind == .audio {
            let missing = !(model?.audio.exists(card.mediaFile) ?? false)
            let duration = (mine?.duration ?? 0) > 0 ? mine!.duration : card.duration
            let time: String
            if missing {
                time = "Datei fehlt"
            } else if let mine {
                time = "\(AudioStore.timeText(mine.position)) / \(AudioStore.timeText(duration))"
            } else {
                time = duration > 0 ? AudioStore.timeText(duration) : ""
            }
            let progress = mine.map { duration > 0 ? $0.position / duration : 0 } ?? 0
            return .media(title: card.text.isEmpty ? "Audio" : card.text, subtitle: card.artist, time: time,
                          progress: progress, playing: mine?.playing ?? false, cover: cover, missing: missing)
        }
        guard card.spotifyURI != nil else { return nil }
        let loading = loadingPreviews.contains(card.uid)
        let title = card.linkTitle.isEmpty ? (loading ? "Wird geladen …" : "Spotify") : card.linkTitle
        let subtitle = card.artist.isEmpty ? "Spotify" : "\(card.artist) · Spotify"
        var time = ""
        var progress: Double?
        if let mine, mine.duration > 0 {
            time = "\(AudioStore.timeText(mine.position)) / \(AudioStore.timeText(mine.duration))"
            progress = mine.position / mine.duration
        } else if mine?.playing == true {
            time = "Spielt in Spotify"
        }
        return .media(title: title, subtitle: subtitle, time: time, progress: progress,
                      playing: mine?.playing ?? false, cover: cover, missing: false)
    }

    /// Inhalt einer Linkkarte: mit Vorschaubild oben oder schlicht (S-018, S-047).
    func linkContent(of card: Card) -> CardContent {
        if let media = mediaContent(of: card) { return media }
        let title = LinkAddress.displayTitle(title: card.linkTitle, address: card.linkURL)
        let domain = loadingPreviews.contains(card.uid) ? "Vorschau wird geladen …"
            : LinkAddress.subtitle(title: card.linkTitle, address: card.linkURL)
        if !card.imageFile.isEmpty, model?.images.exists(card.imageFile) == true {
            return .linkPreview(title: title, domain: LinkAddress.domain(of: card.linkURL))
        }
        return .link(title: title, domain: domain)
    }

    // MARK: Linkvorschau (S-047)

    /// Holt Titel und Vorschaubild der Seite, einmal beim Hinzufügen oder über „Vorschau neu
    /// laden“. Kein Widerrufen-Schritt: Die Vorschau ist eine Anzeige, keine Änderung.
    func loadPreview(_ id: UUID, manual: Bool = false) {
        guard let card = cards[id], card.kind == .link, let url = LinkAddress.strict(card.linkURL),
              url.scheme == "https" || url.scheme == "http", !loadingPreviews.contains(id) else { return }
        let address = card.linkURL
        loadingPreviews.insert(id)
        refreshLayer(card)
        let fetch = previewFetcher
        Task { [weak self] in
            let preview = await fetch(url)
            guard let self else { return }
            // „Lädt“ endet erst, wenn Titel und Bild übernommen sind.
            await self.applyPreview(preview, to: id, address: address, manual: manual)
            self.loadingPreviews.remove(id)
            if let card = self.cards[id] { self.refreshLayer(card) }
        }
    }

    private func applyPreview(_ preview: LinkPreview?, to id: UUID, address: String, manual: Bool) async {
        guard let model, let card = cards[id] ?? CardHistory.card(id, in: model.container.mainContext),
              !card.isDeleted, card.linkURL == address else { return }
        guard let preview else {
            if let card = cards[id] { refreshLayer(card) }
            if manual { model.showNotice("Für diese Seite gibt es keine Vorschau.") }
            return
        }
        var file = ""
        if let data = preview.image {
            let store = model.images
            file = await Task.detached(priority: .userInitiated) { (try? store.importData(data))?.fileName ?? "" }.value
        }
        guard !card.isDeleted, card.linkURL == address else { return }
        if card.linkTitle.isEmpty, !preview.title.isEmpty { card.linkTitle = preview.title }
        if !file.isEmpty { card.imageFile = file }
        let size: CGSize? = card.spotifyURI != nil ? MediaCardLayout.size
            : (!file.isEmpty ? CardGeometry.linkPreviewSize : nil)
        if let size, cards[id] != nil {
            let width = isInColumn(card) ? card.width : size.width
            setRect(of: card, to: CGRect(x: card.x, y: card.y, width: width, height: size.height))
            if let column = card.columnUID, isInColumn(card) { relayoutColumn(column) }
        } else if let size {
            card.width = size.width
            card.height = size.height
        }
        card.modifiedAt = .now
        model.scheduleSave()
        if let card = cards[id] { refreshLayer(card) }
        accessibilityCache = nil
        if manual { announce("Vorschau geladen") }
    }

    var isLoadingPreviews: Bool { !loadingPreviews.isEmpty }

    // MARK: Abspielen (S-048, S-049)

    /// ▶︎/⏸ einer Audio- oder Spotify-Karte. `fraction`: an diese Stelle springen.
    func toggleMedia(_ id: UUID, at fraction: Double? = nil) {
        guard let model, let card = cards[id] else { return }
        if card.kind == .audio {
            guard model.audio.exists(card.mediaFile) else {
                model.showNotice("Die Audiodatei fehlt.")
                return
            }
            model.player.toggleAudio(card: id, url: model.audio.fileURL(card.mediaFile), at: fraction)
        } else if let uri = card.spotifyURI, let url = URL(string: card.linkURL) {
            model.player.toggleSpotify(card: id, uri: uri, webURL: url, at: fraction)
        } else {
            return
        }
        announce(model.player.playingCard == id ? "Spielt" : "Angehalten")
    }

    /// Die Fläche zeigt den neuen Stand einer Karte (Fortschritt, ▶︎/⏸).
    func mediaChanged(_ id: UUID) {
        if let card = cards[id] { refreshLayer(card) }
    }

    /// Klick auf den Knopf oder den Balken einer Audio- oder Spotify-Karte. true, wenn der
    /// Klick dorthin ging und erledigt ist.
    func handleMediaClick(on id: UUID, at p: CGPoint, clickCount: Int) -> Bool {
        guard let card = cards[id], card.isPlayable else { return false }
        let r = rect(of: card)
        let local = CGPoint(x: p.x - r.minX, y: p.y - r.minY)
        let layout = MediaCardLayout(size: r.size)
        let slack = 4 / CGFloat(viewport.zoom)
        if layout.playButton.insetBy(dx: -slack, dy: -slack).contains(local) {
            selection = [id]
            if clickCount == 1 { toggleMedia(id) }
            return true
        }
        let bar = layout.progress.insetBy(dx: 0, dy: -6)
        let active = model?.player.state?.card == id
        if bar.contains(local), active || card.kind == .audio, let fraction = layout.fraction(at: CGPoint(x: local.x, y: layout.progress.midY)) {
            selection = [id]
            if clickCount == 1 { toggleMedia(id, at: fraction) }
            return true
        }
        return false
    }

    func revealAudio(_ id: UUID) {
        guard let card = cards[id], card.kind == .audio, let store = model?.audio, store.exists(card.mediaFile) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL(card.mediaFile)])
    }

    func openInSpotify(_ id: UUID) {
        guard let card = cards[id], let uri = card.spotifyURI, let url = URL(string: uri) else { return }
        if model?.player.spotifyInstalled() == true { openURL(url) } else { openLink(id) }
    }

    /// Menü „Abspielen oder anhalten“ (⇧⌘P): die ausgewählte Karte, sonst die spielende.
    func toggleSelectedMedia() {
        if let id = selectedPlayable ?? model?.player.state?.card { toggleMedia(id) }
    }

    /// Die einzige ausgewählte Audio- oder Spotify-Karte, fürs Menü.
    var selectedPlayable: UUID? {
        guard selection.count == 1, let id = selection.first, cards[id]?.isPlayable == true else { return nil }
        return id
    }

    // MARK: Audio hinzufügen (S-048)

    /// Kopiert Audiodateien in den Audio-Ordner und legt je eine Karte an. Titel, Künstler,
    /// Länge und Cover kommen aus der Datei, sonst gilt der Dateiname.
    @discardableResult
    func importAudio(_ urls: [URL], at point: CGPoint?, actionName: String = "Audio hinzufügen") async -> [Card] {
        guard let model, board != nil else { return [] }
        let store = model.audio
        let results = await Task.detached(priority: .userInitiated) {
            urls.map { url in (url.deletingPathExtension().lastPathComponent, try? store.importFile(at: url)) }
        }.value
        let imported = results.compactMap { name, file in file.map { (name, $0) } }
        let rejected = results.count - imported.count
        if rejected > 0 {
            model.showNotice(rejected == 1 ? "Diese Datei ist kein unterstütztes Audio."
                             : "\(rejected) Dateien sind kein unterstütztes Audio.")
        }
        guard !imported.isEmpty else { return [] }
        var created: [Card] = []
        for (index, (name, file)) in imported.enumerated() {
            let info = await AudioInfo.read(store.fileURL(file))
            var cover = ""
            if let data = info.artwork {
                let images = model.images
                cover = await Task.detached(priority: .userInitiated) { (try? images.importData(data))?.fileName ?? "" }.value
            }
            let size = MediaCardLayout.size
            let center = point ?? visibleCenter
            let origin = CardGeometry.cascaded(CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), index: index)
            let card = Card(kind: .audio, x: origin.x, y: origin.y, width: size.width, height: size.height)
            card.mediaFile = file
            card.text = info.title ?? name
            card.artist = info.artist ?? ""
            card.duration = info.duration
            card.imageFile = cover
            insertCard(card)
            created.append(card)
        }
        selection = Set(created.map(\.uid))
        updateAccessibility()
        registerCreated(created.map(\.uid), name: actionName)
        announce(created.count == 1 ? "Audio hinzugefügt" : "\(created.count) Audiodateien hinzugefügt")
        return created
    }

    /// „Audio hinzufügen …“: die Dateiauswahl des Systems.
    func chooseAudio(at point: CGPoint? = nil) {
        guard board != nil, let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Hinzufügen"
        panel.message = "Wähle Audiodateien für das Board „\(board?.name ?? "")“."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in _ = await self?.importAudio(urls, at: point) }
        }
    }
}

/// Angaben aus einer Audiodatei (ID3, iTunes, …), gelesen mit AVFoundation.
struct AudioInfo {
    var title: String?
    var artist: String?
    var duration: Double = 0
    var artwork: Data?

    static func read(_ url: URL) async -> AudioInfo {
        let asset = AVURLAsset(url: url)
        var info = AudioInfo()
        if let duration = try? await asset.load(.duration), duration.isNumeric { info.duration = duration.seconds }
        let items = (try? await asset.load(.commonMetadata)) ?? []
        func string(_ id: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first,
                  let value = try? await item.load(.stringValue) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        info.title = await string(.commonIdentifierTitle)
        info.artist = await string(.commonIdentifierArtist)
        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first {
            info.artwork = try? await item.load(.dataValue)
        }
        return info
    }
}
