import Foundation

/// Adressen für Linkkarten (S-018 bis S-020). Nur http, https und mailto.
/// Die App ruft eine Adresse nie selbst ab: Titel und Domain kommen aus der Adresse
/// und dem, was der Nutzer eintippt. Geöffnet wird sie nur im Standardbrowser.
public enum LinkAddress {
    public static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Prüft eine eingegebene oder eingesetzte Adresse. Ohne Schema, aber mit Punkt und ohne
    /// Leerzeichen („www.beispiel.de“) wird https:// davorgesetzt. Nil, wenn sie nicht passt.
    public static func parse(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if let url = strict(text) { return url }
        if !text.contains(":"), text.contains("."), !text.hasPrefix("."), !text.hasSuffix(".") {
            return strict("https://" + text)
        }
        return nil
    }

    /// Nur vollständige Adressen mit Schema, z. B. aus der Zwischenablage oder einem Ziehen.
    /// So wird aus normalem Text („z.B.“) keine Linkkarte.
    public static func strict(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), allowedSchemes.contains(scheme) else { return nil }
        if scheme == "mailto" {
            let address = mailAddress(url)
            return address.contains("@") && !address.hasPrefix("@") && !address.hasSuffix("@") ? url : nil
        }
        guard let host = url.host(), !host.isEmpty, text.lowercased().hasPrefix(scheme + "://") else { return nil }
        return url
    }

    /// Was auf der Karte unter dem Titel steht: die Domain ohne „www.“, bei mailto die Mailadresse.
    public static func domain(of address: String) -> String {
        guard let url = URL(string: address) else { return address }
        if url.scheme?.lowercased() == "mailto" { return mailAddress(url) }
        guard var host = url.host() else { return address }
        if host.lowercased().hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Der Titel der Karte: der eigene, sonst die Domain.
    public static func displayTitle(title: String, address: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? domain(of: address) : t
    }

    /// Die zweite Zeile der Karte: die Domain. Ohne eigenen Titel steht die Domain schon als
    /// Titel da, dann zeigt die zweite Zeile die ganze Adresse ohne „https://www.“.
    public static func subtitle(title: String, address: String) -> String {
        guard title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let url = URL(string: address)
        else { return domain(of: address) }
        if url.scheme?.lowercased() == "mailto" { return "E-Mail" }
        var path = url.path()
        if path == "/" { path = "" }
        let rest = domain(of: address) + path
        return rest == domain(of: address) ? address : rest
    }

    private static func mailAddress(_ url: URL) -> String {
        let raw = url.absoluteString.dropFirst("mailto:".count)
        let address = raw.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
        return address.removingPercentEncoding ?? address
    }
}
