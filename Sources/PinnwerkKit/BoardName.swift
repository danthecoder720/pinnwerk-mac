import Foundation

/// Regeln für Boardnamen (S-001, S-002).
public enum BoardName {
    public static let defaultName = "Neues Board"

    /// Entfernt Leerzeichen und Zeilenumbrüche am Rand und fasst innere Leerräume zusammen.
    /// Gibt nil zurück, wenn nichts übrig bleibt: Dann behält das Board seinen alten Namen.
    public static func clean(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// „Neues Board“, „Neues Board 2“, „Neues Board 3“ … – der erste freie Name.
    public static func nextDefault(existing: [String]) -> String {
        let taken = Set(existing)
        if !taken.contains(defaultName) { return defaultName }
        var number = 2
        while taken.contains("\(defaultName) \(number)") { number += 1 }
        return "\(defaultName) \(number)"
    }
}
