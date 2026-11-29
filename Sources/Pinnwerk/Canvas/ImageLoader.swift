import CoreGraphics
import Foundation
import PinnwerkKit

/// Lädt Bilder für Bildkarten im Hintergrund (S-017). Die Fläche fragt nur für Karten in
/// Sichtweite und nur in der Auflösung, die auf dem Bildschirm gebraucht wird. So bleibt
/// der Speicher klein und das Verschieben flüssig, auch mit vielen Bildern.
final class ImageLoader {
    let store: ImageStore
    private var running: Set<String> = []

    init(store: ImageStore) {
        self.store = store
    }

    /// Ruft `done` auf dem Hauptthread auf: mit dem Bild, oder nil, wenn es fehlt oder kaputt ist.
    func load(_ name: String, step: Int, done: @escaping @MainActor (CGImage?) -> Void) {
        let key = "\(name)#\(step)"
        guard !running.contains(key) else { return }
        running.insert(key)
        let store = self.store
        Task.detached(priority: .userInitiated) {
            let image = store.image(name, maxPixels: step)
            await MainActor.run { [weak self] in
                self?.running.remove(key)
                done(image)
            }
        }
    }

    /// Bilder, die gerade geladen werden (für Selbsttest und Messung).
    var pending: Int { running.count }
}
