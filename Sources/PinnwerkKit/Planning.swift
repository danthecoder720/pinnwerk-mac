import CoreGraphics
import Foundation
import SwiftData

// Phase 11 (Planen): Aufgabenlisten (S-050, S-051) und Farbkarten (S-052).

/// Eine Aufgabe in einer Aufgabenliste.
public struct TaskItem: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var done: Bool
    /// Fällig am (mit Uhrzeit); nil heißt: ohne Datum.
    public var due: Date?
    /// Zur Fälligkeit mit einer Mitteilung von macOS erinnern.
    public var remind: Bool

    public init(id: UUID = UUID(), text: String, done: Bool = false, due: Date? = nil, remind: Bool = true) {
        self.id = id
        self.text = text
        self.done = done
        self.due = due
        self.remind = remind
    }
}

public enum TaskList {
    public static func decode(_ data: Data) -> [TaskItem] {
        guard !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([TaskItem].self, from: data)) ?? []
    }

    public static func encode(_ items: [TaskItem]) -> Data {
        (try? JSONEncoder().encode(items)) ?? Data()
    }

    /// Text zum Bearbeiten: eine Aufgabe pro Zeile.
    public static func editorText(_ items: [TaskItem]) -> String {
        items.map(\.text).joined(separator: "\n")
    }

    /// Neue Zeilen aus dem Bearbeiten auf die alten Aufgaben legen: Eine Zeile mit gleichem
    /// Text behält ihre Aufgabe (Häkchen, Datum), sonst die Aufgabe an derselben Stelle.
    /// `dropEmpty`: leere Zeilen fallen weg (beim Beenden des Bearbeitens).
    public static func merged(_ old: [TaskItem], lines: [String], dropEmpty: Bool = false) -> [TaskItem] {
        var used = Set<UUID>()
        var result: [TaskItem?] = Array(repeating: nil, count: lines.count)
        for (i, line) in lines.enumerated() {
            if let match = old.first(where: { !used.contains($0.id) && $0.text == line && !line.isEmpty }) {
                used.insert(match.id)
                result[i] = match
            }
        }
        for (i, line) in lines.enumerated() where result[i] == nil {
            if i < old.count, !used.contains(old[i].id) {
                var item = old[i]
                item.text = line
                used.insert(item.id)
                result[i] = item
            } else {
                result[i] = TaskItem(text: line)
            }
        }
        let items = result.compactMap { $0 }
        return dropEmpty ? items.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } : items
    }

    /// „2 von 5 erledigt“.
    public static func summary(_ items: [TaskItem]) -> String {
        if items.isEmpty { return "Keine Aufgaben" }
        let done = items.filter(\.done).count
        return "\(done) von \(items.count) erledigt"
    }

    public static func isOverdue(_ item: TaskItem, now: Date = .now) -> Bool {
        guard let due = item.due, !item.done else { return false }
        return due < now
    }

    /// Kurz für die Karte: „Heute 9:00“, „Morgen 14:30“, „Gestern“, „Mo., 1. Dez.“
    public static func dueText(_ due: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        // Feste Muster, damit die Angabe nicht von Systemeinstellungen abhängt.
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "de_DE")
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.dateFormat = pattern
            return f.string(from: due)
        }
        let time = format("HH:mm")
        if calendar.isDate(due, inSameDayAs: now) { return "Heute \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(due, inSameDayAs: tomorrow) { return "Morgen \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(due, inSameDayAs: yesterday) { return "Gestern" }
        return format(calendar.isDate(due, equalTo: now, toGranularity: .year) ? "EEE, d. MMM" : "EEE, d. MMM yyyy")
    }

    /// Startwert für „Fällig“: morgen 9:00.
    public static func defaultDue(now: Date = .now, calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }
}

/// Aufbau einer Aufgabenliste: eine Zeile pro Aufgabe, links der Kreis zum Abhaken.
public struct TaskLayout: Equatable, Sendable {
    public static let inset = 12.0
    public static let rowHeight = 28.0
    public static let checkSize = 16.0
    public static let width = 240.0

    public var rows: [CGRect]
    public var checks: [CGRect]

    public init(width: Double, count: Int) {
        let i = Self.inset
        rows = (0..<count).map { CGRect(x: i, y: i + Double($0) * Self.rowHeight, width: max(0, width - 2 * i), height: Self.rowHeight) }
        checks = rows.map { CGRect(x: $0.minX, y: $0.midY - Self.checkSize / 2, width: Self.checkSize, height: Self.checkSize) }
    }

    /// Höhe der Karte für `count` Aufgaben (mindestens eine Zeile).
    public static func height(count: Int) -> Double {
        2 * inset + Double(max(count, 1)) * rowHeight
    }

    /// Welcher Kreis liegt unter dem Punkt (Kartenkoordinaten)? Etwas Spielraum ringsum.
    public func check(at p: CGPoint, slack: Double = 6) -> Int? {
        checks.firstIndex { $0.insetBy(dx: -slack, dy: -slack).contains(p) }
    }
}

// MARK: Farbkarten (S-052)

public enum SwatchFormat: String, CaseIterable, Sendable {
    case hex, rgb, hsl
    public var title: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        }
    }
    public static func named(_ raw: String) -> SwatchFormat { SwatchFormat(rawValue: raw) ?? .hex }
}

/// Eine Farbe im sRGB-Raum, Anteile 0 bis 1.
public struct SwatchColor: Equatable, Sendable {
    public var r, g, b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = min(1, max(0, r))
        self.g = min(1, max(0, g))
        self.b = min(1, max(0, b))
    }

    /// „#4A90D9“, „4a90d9“ oder kurz „#48D“.
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    /// Liest HEX, „rgb(74, 144, 217)“ und „hsl(211, 65%, 57%)“, auch ohne Klammern.
    public static func parse(_ text: String) -> SwatchColor? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hex = SwatchColor(hex: t) { return hex }
        let numbers = t.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard numbers.count == 3 else { return nil }
        if t.hasPrefix("hsl") {
            guard numbers[1] <= 100, numbers[2] <= 100 else { return nil }
            return SwatchColor(h: numbers[0], s: numbers[1] / 100, l: numbers[2] / 100)
        }
        guard numbers.allSatisfy({ $0 <= 255 }) else { return nil }
        return SwatchColor(r: numbers[0] / 255, g: numbers[1] / 255, b: numbers[2] / 255)
    }

    private var bytes: (Int, Int, Int) { (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())) }

    public var hex: String {
        let (r, g, b) = bytes
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Farbton 0–360, Sättigung und Helligkeit 0–1.
    public var hsl: (h: Double, s: Double, l: Double) {
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        guard maxV != minV else { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        switch maxV {
        case r: h = (g - b) / d + (g < b ? 6 : 0)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h *= 60
        return (h, s, l)
    }

    public init(h: Double, s: Double, l: Double) {
        func f(_ n: Double) -> Double {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            let a = s * min(l, 1 - l)
            return l - a * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(r: f(0), g: f(8), b: f(4))
    }

    public func text(_ format: SwatchFormat) -> String {
        switch format {
        case .hex: return hex
        case .rgb:
            let (r, g, b) = bytes
            return "rgb(\(r), \(g), \(b))"
        case .hsl:
            let v = hsl
            return "hsl(\(Int(v.h.rounded()) % 360), \(Int((v.s * 100).rounded()))%, \(Int((v.l * 100).rounded()))%)"
        }
    }

    /// Helle Farben bekommen dunkle Schrift (relative Leuchtdichte nach WCAG).
    public var isLight: Bool {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) > 0.4
    }
}

public enum SwatchLayout {
    public static let size = CGSize(width: 180, height: 180)
    /// Höhe des Textteils unter der Farbfläche.
    public static let textHeight = 52.0
    public static let defaultHex = "#4A90D9"
}

/// Eine Erinnerung, die als Mitteilung von macOS geplant werden soll (S-051).
public struct PlannedReminder: Equatable, Sendable {
    public static let prefix = "pinnwerk.task."
    public var id: String
    public var title: String
    public var body: String
    public var date: Date
    public var cardID: UUID

    public init(id: String, title: String, body: String, date: Date, cardID: UUID) {
        (self.id, self.title, self.body, self.date, self.cardID) = (id, title, body, date, cardID)
    }

    /// Alle Erinnerungen aus Aufgabenlisten: offen, mit Datum in der Zukunft, „Erinnern“ an.
    @MainActor
    public static func all(in context: ModelContext, now: Date = .now) -> [PlannedReminder] {
        let raw = CardKind.tasks.rawValue
        let cards = (try? context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.kindRaw == raw }))) ?? []
        return cards.filter { !$0.isDeleted && $0.board != nil }.flatMap { reminders(for: $0, now: now) }
    }

    @MainActor
    public static func reminders(for card: Card, now: Date = .now) -> [PlannedReminder] {
        let place = card.board.map { "Board „\($0.name)“" } ?? "Pinnwerk"
        return TaskList.decode(card.items).compactMap { item in
            guard !item.done, item.remind, let due = item.due, due > now else { return nil }
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return PlannedReminder(id: prefix + item.id.uuidString, title: text.isEmpty ? "Aufgabe" : text,
                                   body: place, date: due, cardID: card.uid)
        }
    }
}
