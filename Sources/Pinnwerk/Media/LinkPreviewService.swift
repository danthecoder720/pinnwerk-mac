import AppKit
import LinkPresentation
import PinnwerkKit

/// Titel und Vorschaubild einer Web-Seite (S-047), über LinkPresentation von Apple.
/// Abgerufen wird nur die eine Adresse, die man gerade hinzugefügt hat, nie beim Öffnen
/// eines Boards. Keine fremde Bibliothek, kein eigener Server.
struct LinkPreview: Sendable {
    var title: String
    var image: Data?
}

enum LinkPreviewService {
    /// nil, wenn die Seite nicht antwortet oder keine Angaben liefert.
    static func fetch(_ url: URL) async -> LinkPreview? {
        let provider = LPMetadataProvider()
        provider.timeout = 15
        provider.shouldFetchSubresources = true
        guard let metadata = try? await provider.startFetchingMetadata(for: url) else { return nil }
        let title = metadata.title ?? ""
        var image: Data?
        if let item = metadata.imageProvider {
            image = await withCheckedContinuation { continuation in
                _ = item.loadDataRepresentation(for: .image) { data, _ in continuation.resume(returning: data) }
            }
        }
        guard !title.isEmpty || image != nil else { return nil }
        return LinkPreview(title: title, image: image)
    }
}
