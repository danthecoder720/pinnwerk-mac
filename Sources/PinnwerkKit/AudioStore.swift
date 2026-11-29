import Foundation
import UniformTypeIdentifiers

/// Der Audio-Ordner der App (S-048). Wie bei Bildern wird jede Datei beim Hinzufügen kopiert;
/// das Original bleibt unberührt und darf danach verschwinden. Dateinamen sind
/// `<UUID>.<endung>`, nur solche Dateien gelten als Audio der App. Kein Netzwerk.
public struct AudioStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public enum ImportError: Error, Equatable {
        case notAudio
        case unreadable
    }

    public func fileURL(_ name: String) -> URL { directory.appending(path: name) }
    public func exists(_ name: String) -> Bool {
        !name.isEmpty && FileManager.default.fileExists(atPath: fileURL(name).path)
    }

    /// Ist die Datei Audio, das macOS abspielen kann? Entscheidet nach dem Dateityp.
    public static func isSupportedAudio(_ url: URL) -> Bool {
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .audio)
    }

    /// Kopiert eine Audiodatei in den Audio-Ordner. Gibt den neuen Dateinamen zurück.
    public func importFile(at url: URL) throws -> String {
        guard Self.isSupportedAudio(url) else { throw ImportError.notAudio }
        return try copy(url)
    }

    /// Eigene Kopie, für die Sicherung beim Einlesen.
    public func duplicate(_ url: URL) throws -> String {
        guard Self.isSupportedAudio(url) else { throw ImportError.notAudio }
        return try copy(url)
    }

    private func copy(_ url: URL) throws -> String {
        let name = "\(UUID().uuidString).\(url.pathExtension.lowercased())"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: fileURL(name))
        } catch {
            throw ImportError.unreadable
        }
        return name
    }

    /// Audiodateien der App, auf die keine Karte mehr zeigt.
    public func orphans(referenced: Set<String>) -> [URL] {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        return files.filter { ImageStore.isOwnFileName($0) && !referenced.contains($0) }.map(fileURL)
    }

    /// „3:07“ bzw. „1:02:03“ für Dauer und Position.
    public static func timeText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
