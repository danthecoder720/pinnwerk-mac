import AppleArchive
import Foundation
import SwiftData
import System

/// Sicherung aller Boards samt Bildern in einer `.pinnwerk-backup`-Datei (S-027, S-028).
///
/// Die Datei ist ein Apple Archive (Teil von macOS, LZFSE-komprimiert) mit
///   boards.json   Formatkennung, Formatversion und alle Boards mit ihren Karten
///   Images/       die Originale aller Bilder, auf die eine Karte zeigt (auch Linkvorschauen, Cover)
///   Audio/        ab Version 5: die Audiodateien der Audiokarten
///
/// Lesen ist streng: Was nicht genau so aussieht, wird abgelehnt, bevor sich irgendetwas
/// an den Daten ändert. Beim Einlesen bekommen Bilder immer neue eigene Dateien.
public enum Backup {
    public static let fileExtension = "pinnwerk-backup"
    public static let formatName = "pinnwerk-backup"
    /// Steigt, wenn sich der Aufbau von boards.json ändert. Ältere Versionen bleiben lesbar.
    public static let formatVersion = 7
    static let manifestName = "boards.json"
    static let imagesFolder = "Images"
    static let audioFolder = "Audio"

    // MARK: Inhalt

    public struct BoardRecord: Codable, Equatable, Sendable {
        public var uid: UUID
        public var name: String
        public var sortIndex: Int
        public var createdAt: Date
        public var viewportX: Double
        public var viewportY: Double
        public var zoom: Double
        /// Ab Version 2: Unterboard (liegt als Board-Karte in einem anderen Board).
        public var isNested: Bool = false
        /// Ab Version 3: Farbe und Symbol des Boards.
        public var color: String = ""
        public var symbol: String = ""
        /// Ab Version 7: Hintergrund (Muster, Farbe, Bild aus Images/).
        public var background: String = ""
        public var backgroundColor: String = ""
        public var backgroundImage: String = ""
        public var cards: [CardSnapshot]

        public init(_ board: Board) {
            uid = board.uid
            name = board.name
            sortIndex = board.sortIndex
            createdAt = board.createdAt
            viewportX = board.viewportX
            viewportY = board.viewportY
            zoom = board.zoom
            isNested = board.isNested
            color = board.color
            symbol = board.symbol
            background = board.background
            backgroundColor = board.backgroundColor
            backgroundImage = board.backgroundImage
            cards = board.cards.filter { !$0.isDeleted }.map(CardSnapshot.init)
                .sorted { ($0.zIndex, $0.uid.uuidString) < ($1.zIndex, $1.uid.uuidString) }
        }

        enum CodingKeys: String, CodingKey { case uid, name, sortIndex, createdAt, viewportX, viewportY, zoom, isNested, color, symbol, background, backgroundColor, backgroundImage, cards }

        /// Liest auch Sicherungen von Version 1 (ohne isNested).
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            uid = try c.decode(UUID.self, forKey: .uid)
            name = try c.decode(String.self, forKey: .name)
            sortIndex = try c.decode(Int.self, forKey: .sortIndex)
            createdAt = try c.decode(Date.self, forKey: .createdAt)
            viewportX = try c.decode(Double.self, forKey: .viewportX)
            viewportY = try c.decode(Double.self, forKey: .viewportY)
            zoom = try c.decode(Double.self, forKey: .zoom)
            isNested = try c.decodeIfPresent(Bool.self, forKey: .isNested) ?? false
            color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
            symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? ""
            background = try c.decodeIfPresent(String.self, forKey: .background) ?? ""
            backgroundColor = try c.decodeIfPresent(String.self, forKey: .backgroundColor) ?? ""
            backgroundImage = try c.decodeIfPresent(String.self, forKey: .backgroundImage) ?? ""
            cards = try c.decode([CardSnapshot].self, forKey: .cards)
        }
    }

    public struct Manifest: Codable, Equatable, Sendable {
        public var format: String
        public var version: Int
        public var createdAt: Date
        public var boards: [BoardRecord]

        public var cardCount: Int { boards.reduce(0) { $0 + $1.cards.count } }
        public var imageFiles: Set<String> {
            Set(boards.flatMap(\.cards).filter { !$0.imageFile.isEmpty }.map(\.imageFile))
                .union(boards.map(\.backgroundImage).filter { !$0.isEmpty })
        }
        public var audioFiles: Set<String> {
            Set(boards.flatMap(\.cards).filter { $0.kind == .audio && !$0.mediaFile.isEmpty }.map(\.mediaFile))
        }
    }

    public enum Mode: Sendable { case add, replace }

    public enum BackupError: Error, Equatable, Sendable {
        /// Keine Pinnwerk-Sicherung, beschädigt oder unvollständig.
        case notABackup
        /// Von einer neueren Pinnwerk-Version geschrieben.
        case newerVersion(Int)
        case writeFailed
        case cancelled
    }

    /// Alle Boards in der gespeicherten Reihenfolge.
    public static func manifest(from context: ModelContext, now: Date = .now) throws -> Manifest {
        let boards = try context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))
        return Manifest(format: formatName, version: formatVersion, createdAt: now,
                        boards: boards.filter { !$0.isDeleted }.map(BoardRecord.init))
    }

    // MARK: Schreiben (S-027)

    /// Schreibt die Sicherung nach `destination`. Erst in eine Datei daneben, dann umbenannt,
    /// damit eine halb geschriebene Sicherung nie eine alte überschreibt. Bilder, deren Datei
    /// fehlt, fehlen auch in der Sicherung; die Karte zeigt dann nach dem Einlesen „Bild fehlt“.
    public static func write(_ manifest: Manifest, images: ImageStore, audio: AudioStore? = nil, to destination: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appending(path: "Pinnwerk-Sicherung-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: staging) }
        let imagesDir = staging.appending(path: imagesFolder, directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            // Zeitpunkte als Sekunden seit 1.1.2001, so wie macOS sie intern speichert:
            // verlustfrei bis auf die letzte Stelle (Umrechnen auf 1970 würde runden).
            encoder.dateEncodingStrategy = .deferredToDate
            try encoder.encode(manifest).write(to: staging.appending(path: manifestName))
            for name in manifest.imageFiles where ImageStore.isOwnFileName(name) && images.exists(name) {
                // Harte Verknüpfung statt Kopie, wo es geht: schnell und ohne doppelten Platz.
                let target = imagesDir.appending(path: name)
                if (try? fm.linkItem(at: images.fileURL(name), to: target)) == nil {
                    try fm.copyItem(at: images.fileURL(name), to: target)
                }
            }
            if let audio, !manifest.audioFiles.isEmpty {
                let audioDir = staging.appending(path: audioFolder, directoryHint: .isDirectory)
                try fm.createDirectory(at: audioDir, withIntermediateDirectories: true)
                for name in manifest.audioFiles where ImageStore.isOwnFileName(name) && audio.exists(name) {
                    let target = audioDir.appending(path: name)
                    if (try? fm.linkItem(at: audio.fileURL(name), to: target)) == nil {
                        try fm.copyItem(at: audio.fileURL(name), to: target)
                    }
                }
            }
        } catch {
            throw BackupError.writeFailed
        }
        let partial = destination.deletingLastPathComponent()
            .appending(path: ".\(destination.lastPathComponent).\(UUID().uuidString).teil")
        defer { try? fm.removeItem(at: partial) }
        try archive(staging, to: partial)
        do {
            if fm.fileExists(atPath: destination.path) {
                _ = try fm.replaceItemAt(destination, withItemAt: partial)
            } else {
                try fm.moveItem(at: partial, to: destination)
            }
        } catch {
            throw BackupError.writeFailed
        }
    }

    static func archive(_ source: URL, to file: URL) throws {
        guard let output = ArchiveByteStream.fileStream(path: FilePath(file.path), mode: .writeOnly,
                                                        options: [.create, .truncate],
                                                        permissions: FilePermissions(rawValue: 0o644)) else {
            throw BackupError.writeFailed
        }
        guard let compressed = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: output) else {
            try? output.close()
            throw BackupError.writeFailed
        }
        guard let encoder = ArchiveStream.encodeStream(writingTo: compressed) else {
            try? compressed.close()
            try? output.close()
            throw BackupError.writeFailed
        }
        var failed = false
        do {
            let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT,MOD,MTM")!
            try encoder.writeDirectoryContents(archiveFrom: FilePath(source.path), keySet: keys)
        } catch {
            failed = true
        }
        // Reihenfolge wichtig: Erst beim Schließen werden die letzten Daten geschrieben.
        do { try encoder.close() } catch { failed = true }
        do { try compressed.close() } catch { failed = true }
        do { try output.close() } catch { failed = true }
        if failed { throw BackupError.writeFailed }
    }

    // MARK: Lesen (S-028)

    /// Eine geöffnete, geprüfte Sicherung. Der entpackte Inhalt liegt in einem eigenen
    /// Ordner im Temp-Verzeichnis, bis `discard()` ihn entfernt.
    public struct Opened: Sendable {
        public let manifest: Manifest
        public let folder: URL
        /// Bilder, die in der Sicherung wirklich vorhanden sind.
        public let availableImages: Set<String>
        /// Audiodateien, die in der Sicherung wirklich vorhanden sind (ab Version 5).
        public var availableAudio: Set<String> = []

        var imagesDir: URL { folder.appending(path: Backup.imagesFolder, directoryHint: .isDirectory) }
        var audioDir: URL { folder.appending(path: Backup.audioFolder, directoryHint: .isDirectory) }
        public func discard() { try? FileManager.default.removeItem(at: folder) }
    }

    /// Entpackt und prüft eine Sicherung. Wirft `notABackup`, wenn die Datei kein Apple Archive
    /// ist, boards.json fehlt oder nicht passt, oder Einträge außerhalb des Ordners landen würden.
    public static func open(_ file: URL) throws -> Opened {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "Pinnwerk-Import-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try extract(file, to: folder)
            let opened = try validate(folder)
            return opened
        } catch {
            try? fm.removeItem(at: folder)
            if let error = error as? BackupError { throw error }
            throw BackupError.notABackup
        }
    }

    private static func extract(_ file: URL, to folder: URL) throws {
        guard let input = ArchiveByteStream.fileStream(path: FilePath(file.path), mode: .readOnly, options: [],
                                                       permissions: FilePermissions(rawValue: 0o644)) else {
            throw BackupError.notABackup
        }
        defer { try? input.close() }
        guard let decompressed = ArchiveByteStream.decompressionStream(readingFrom: input) else { throw BackupError.notABackup }
        defer { try? decompressed.close() }
        guard let decoder = ArchiveStream.decodeStream(readingFrom: decompressed) else { throw BackupError.notABackup }
        defer { try? decoder.close() }
        guard let extractor = ArchiveStream.extractStream(extractingTo: FilePath(folder.path),
                                                          flags: [.ignoreOperationNotPermitted]) else {
            throw BackupError.notABackup
        }
        defer { try? extractor.close() }
        var unsafe = false
        // Nur normale Dateien und Ordner mit harmlosen Pfaden; alles andere wird übersprungen
        // und macht die Sicherung ungültig (z. B. „../“ oder symbolische Verknüpfungen).
        _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor) { _, path, data in
            let text = path.string
            let parts = text.split(separator: "/")
            var isPlain = true
            if case .header(let header) = data,
               case .uint(_, let value) = header.field(forKey: ArchiveHeader.FieldKey("TYP")) {
                isPlain = value == UInt64(ArchiveHeader.EntryType.regularFile.rawValue)
                    || value == UInt64(ArchiveHeader.EntryType.directory.rawValue)
            }
            if text.hasPrefix("/") || parts.contains("..") || !isPlain || parts.count > 2 {
                unsafe = true
                return .skip
            }
            return .ok
        }
        if unsafe { throw BackupError.notABackup }
    }

    static func validate(_ folder: URL) throws -> Opened {
        let fm = FileManager.default
        let manifestURL = folder.appending(path: manifestName)
        guard let values = try? manifestURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let data = try? Data(contentsOf: manifestURL) else { throw BackupError.notABackup }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        // Erst nur Kennung und Version lesen, damit eine neuere Version richtig gemeldet wird.
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? decoder.decode(Header.self, from: data), header.format == formatName else {
            throw BackupError.notABackup
        }
        guard header.version <= formatVersion else { throw BackupError.newerVersion(header.version) }
        guard let manifest = try? decoder.decode(Manifest.self, from: data) else { throw BackupError.notABackup }
        // Doppelte IDs würden beim Einlesen Karten überschreiben.
        let boardIDs = manifest.boards.map(\.uid), cardIDs = manifest.boards.flatMap(\.cards).map(\.uid)
        guard Set(boardIDs).count == boardIDs.count, Set(cardIDs).count == cardIDs.count else {
            throw BackupError.notABackup
        }
        var available = Set<String>()
        let imagesDir = folder.appending(path: imagesFolder, directoryHint: .isDirectory)
        for name in manifest.imageFiles where ImageStore.isOwnFileName(name) {
            let url = imagesDir.appending(path: name)
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if v?.isRegularFile == true, v?.isSymbolicLink != true, fm.fileExists(atPath: url.path) {
                available.insert(name)
            }
        }
        var audio = Set<String>()
        let audioDir = folder.appending(path: audioFolder, directoryHint: .isDirectory)
        for name in manifest.audioFiles where ImageStore.isOwnFileName(name) {
            let url = audioDir.appending(path: name)
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if v?.isRegularFile == true, v?.isSymbolicLink != true, fm.fileExists(atPath: url.path) {
                audio.insert(name)
            }
        }
        return Opened(manifest: manifest, folder: folder, availableImages: available, availableAudio: audio)
    }

    // MARK: Einlesen

    /// Schritt 1, im Hintergrund: Bilder der Sicherung als neue eigene Dateien in den
    /// Bilder-Ordner kopieren. Gibt alt → neu zurück. `progress(fertig, gesamt)`;
    /// `isCancelled` wird vor jedem Bild gefragt, dann werden die Kopien wieder entfernt.
    public static func copyImages(of opened: Opened, into images: ImageStore,
                                  progress: @Sendable (Int, Int) -> Void = { _, _ in },
                                  isCancelled: @Sendable () -> Bool = { false }) throws -> [String: String] {
        var mapping: [String: String] = [:]
        let names = opened.availableImages.sorted()
        for (index, name) in names.enumerated() {
            if isCancelled() {
                removeCopies(mapping, from: images)
                throw BackupError.cancelled
            }
            if let new = try? images.duplicate(opened.imagesDir.appending(path: name)) { mapping[name] = new }
            progress(index + 1, names.count)
        }
        return mapping
    }

    /// Wie `copyImages`, für die Audiodateien (ab Version 5). Gibt alt → neu zurück.
    public static func copyAudio(of opened: Opened, into audio: AudioStore,
                                 isCancelled: @Sendable () -> Bool = { false }) throws -> [String: String] {
        var mapping: [String: String] = [:]
        for name in opened.availableAudio.sorted() {
            if isCancelled() {
                for new in mapping.values { try? FileManager.default.removeItem(at: audio.fileURL(new)) }
                throw BackupError.cancelled
            }
            if let new = try? audio.duplicate(opened.audioDir.appending(path: name)) { mapping[name] = new }
        }
        return mapping
    }

    /// Kopien wieder entfernen, wenn das Einlesen abgebrochen wird oder scheitert.
    public static func removeCopies(_ mapping: [String: String], from images: ImageStore) {
        for name in mapping.values {
            try? FileManager.default.removeItem(at: images.fileURL(name))
            try? FileManager.default.removeItem(at: images.thumbURL(name))
        }
    }

    public struct Result: Equatable, Sendable {
        public var boards: Int
        public var cards: Int
        /// Die Boards der Sicherung oben in der Seitenleiste (ohne Unterboards), in ihrer Reihenfolge.
        public var boardIDs: [UUID]
    }

    /// Schritt 2, auf dem Hauptthread: Boards und Karten in die Datenbank schreiben und speichern.
    /// „Hinzufügen“ hängt die Boards hinten an und gibt allen neue IDs, damit nichts Vorhandenes
    /// überschrieben wird. „Ersetzen“ löscht vorher alle Boards und behält die IDs der Sicherung.
    /// Scheitert das Speichern, wird alles zurückgenommen.
    @discardableResult
    public static func apply(_ manifest: Manifest, imageMapping: [String: String], audioMapping: [String: String] = [:],
                             mode: Mode, in context: ModelContext) throws -> Result {
        do {
            var existing = try context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))
            if mode == .replace {
                for board in existing { context.delete(board) }
                existing = []
            }
            var nextIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
            var ids: [UUID] = []
            var cardCount = 0
            // „Hinzufügen“ vergibt neue IDs; Verweise auf Boards und Spalten ziehen mit.
            var boardIDs: [UUID: UUID] = [:], cardIDs: [UUID: UUID] = [:]
            for record in manifest.boards {
                boardIDs[record.uid] = mode == .replace ? record.uid : UUID()
                for card in record.cards { cardIDs[card.uid] = mode == .replace ? card.uid : UUID() }
            }
            for record in manifest.boards.sorted(by: { $0.sortIndex < $1.sortIndex }) {
                let board = Board(name: record.name, sortIndex: nextIndex)
                nextIndex += 1
                board.uid = boardIDs[record.uid]!
                board.isNested = record.isNested
                board.color = record.color
                board.symbol = record.symbol
                board.background = record.background
                board.backgroundColor = record.backgroundColor
                // Fehlt das Bild in der Sicherung, bleibt der Hintergrund ohne Bild.
                board.backgroundImage = record.backgroundImage.isEmpty ? "" : imageMapping[record.backgroundImage] ?? ""
                board.createdAt = record.createdAt
                board.viewportX = record.viewportX
                board.viewportY = record.viewportY
                board.zoom = record.zoom
                context.insert(board)
                for snapshot in record.cards {
                    let card = Card(kind: snapshot.kind, x: snapshot.x, y: snapshot.y)
                    snapshot.write(to: card)
                    card.uid = cardIDs[snapshot.uid]!
                    card.refBoard = snapshot.refBoard.flatMap { boardIDs[$0] ?? (mode == .replace ? $0 : nil) }
                    card.columnUID = snapshot.columnUID.flatMap { cardIDs[$0] }
                    card.fromCard = snapshot.fromCard.flatMap { cardIDs[$0] }
                    card.toCard = snapshot.toCard.flatMap { cardIDs[$0] }
                    if card.kind == .image {
                        // Fehlt das Bild in der Sicherung, zeigt die Karte „Bild fehlt“.
                        card.imageFile = imageMapping[snapshot.imageFile] ?? snapshot.imageFile
                    } else if !snapshot.imageFile.isEmpty {
                        // Linkvorschau oder Cover: fehlt das Bild, zeigt die Karte keines.
                        card.imageFile = imageMapping[snapshot.imageFile] ?? ""
                    }
                    if card.kind == .audio {
                        // Fehlt die Datei, zeigt die Karte „Audio fehlt“.
                        card.mediaFile = audioMapping[snapshot.mediaFile] ?? snapshot.mediaFile
                    }
                    context.insert(card)
                    card.board = board
                    cardCount += 1
                }
                if !record.isNested { ids.append(board.uid) }
            }
            try context.save()
            return Result(boards: manifest.boards.count, cards: cardCount, boardIDs: ids)
        } catch {
            context.rollback()
            throw BackupError.writeFailed
        }
    }

    /// Vorschlag für den Dateinamen: „Pinnwerk-Sicherung 2026-11-29.pinnwerk-backup“.
    public static func suggestedName(for date: Date = .now, timeZone: TimeZone = .current) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
        return "Pinnwerk-Sicherung \(day).\(fileExtension)"
    }
}
