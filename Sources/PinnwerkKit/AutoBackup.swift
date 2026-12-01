import Foundation

/// Automatische Sicherung (S-056, S-057): einmal am Tag eine Sicherung in einen Ordner,
/// den man in den Einstellungen wählt. Die Dateien heißen
/// „Automatische Sicherung 2026-12-01.pinnwerk-backup“. Nur Dateien mit genau diesem
/// Namensmuster räumt Pinnwerk wieder auf; alles andere im Ordner bleibt unberührt.
public enum AutoBackup {
    public static let prefix = "Automatische Sicherung "
    /// So viele automatische Sicherungen bleiben liegen; ältere werden aufgeräumt.
    public static let keep = 14

    public static func fileName(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return prefix + String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) + "." + Backup.fileExtension
    }

    /// Der Tag einer automatischen Sicherung aus ihrem Namen, sonst nil.
    public static func day(of fileName: String, calendar: Calendar = .current) -> Date? {
        let suffix = "." + Backup.fileExtension
        guard fileName.hasPrefix(prefix), fileName.hasSuffix(suffix) else { return nil }
        let middle = fileName.dropFirst(prefix.count).dropLast(suffix.count)
        let parts = middle.split(separator: "-", omittingEmptySubsequences: false)
        guard middle.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d
        guard let date = calendar.date(from: c),
              calendar.component(.month, from: date) == m, calendar.component(.day, from: date) == d else { return nil }
        return date
    }

    /// Fällig, wenn es für heute noch keine automatische Sicherung gibt.
    public static func isDue(existing fileNames: [String], now: Date = .now, calendar: Calendar = .current) -> Bool {
        !fileNames.contains(fileName(for: now, calendar: calendar))
    }

    /// Automatische Sicherungen, die über `keep` hinaus älter sind. Fremde Dateien nie.
    public static func expired(_ fileNames: [String], keep: Int = keep, calendar: Calendar = .current) -> [String] {
        let dated = fileNames.compactMap { name in day(of: name, calendar: calendar).map { (name, $0) } }
            .sorted { $0.1 > $1.1 }
        return dated.dropFirst(max(keep, 1)).map(\.0)
    }

    /// Eine Sicherung im Ordner, für die Liste in den Einstellungen.
    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: URL { url }
        public var url: URL
        public var date: Date
        public var size: Int64
        public var isAutomatic: Bool
    }

    /// Alle Pinnwerk-Sicherungen im Ordner (auch selbst exportierte), die neuesten zuerst.
    public static func entries(in folder: URL) -> [Entry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        return urls.filter { $0.pathExtension == Backup.fileExtension }.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { return nil }
            return Entry(url: url, date: v.contentModificationDate ?? .distantPast, size: Int64(v.fileSize ?? 0),
                         isAutomatic: day(of: url.lastPathComponent) != nil)
        }.sorted { $0.date > $1.date }
    }

    public enum Outcome: Equatable, Sendable {
        case written(URL)
        case notDue
        case folderMissing
        case failed
    }

    /// Schreibt die heutige Sicherung, wenn sie fällig ist (oder `force`), und räumt danach
    /// alte automatische Sicherungen auf. `discard` entfernt eine alte Datei (in der App: in
    /// den Papierkorb des Macs). Läuft im Hintergrund.
    /// Der Ordner wird angelegt, aber nur, wenn sein übergeordneter Ordner da ist: Ist eine
    /// externe Platte nicht angeschlossen, entsteht kein Ordner auf der internen.
    public static func run(_ manifest: Backup.Manifest, images: ImageStore, audio: AudioStore?, folder: URL,
                           force: Bool = false, now: Date = .now, calendar: Calendar = .current,
                           discard: (URL) -> Void) -> Outcome {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if !fm.fileExists(atPath: folder.path, isDirectory: &isDir) {
            let parent = folder.deletingLastPathComponent()
            guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue,
                  (try? fm.createDirectory(at: folder, withIntermediateDirectories: false)) != nil else { return .folderMissing }
        } else if !isDir.boolValue {
            return .folderMissing
        }
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        guard force || isDue(existing: names, now: now, calendar: calendar) else { return .notDue }
        let target = folder.appending(path: fileName(for: now, calendar: calendar))
        do {
            try Backup.write(manifest, images: images, audio: audio, to: target)
        } catch {
            return .failed
        }
        let after = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in expired(after, calendar: calendar) { discard(folder.appending(path: name)) }
        return .written(target)
    }
}
