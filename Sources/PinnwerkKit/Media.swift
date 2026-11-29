import CoreGraphics
import Foundation

/// Spotify-Links (S-049). Pinnwerk spielt Spotify nicht selbst ab; es erkennt den Link und
/// lässt die Spotify-App das Lied spielen.
public enum SpotifyLink {
    public static let kinds: Set<String> = ["track", "album", "playlist", "episode", "show", "artist"]

    /// „spotify:track:ID“ für einen Link auf open.spotify.com (auch mit Sprachteil wie
    /// /intl-de/), sonst nil.
    public static func uri(for address: String) -> String? {
        guard let url = URL(string: address), url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == "open.spotify.com" else { return nil }
        var parts = url.pathComponents.filter { $0 != "/" }
        if let first = parts.first, first.hasPrefix("intl-") { parts.removeFirst() }
        guard parts.count >= 2, kinds.contains(parts[0]), isID(parts[1]) else { return nil }
        return "spotify:\(parts[0]):\(parts[1])"
    }

    /// Wandelt „spotify:track:ID“ (so liefert es die Spotify-App beim Ziehen) in den Web-Link.
    public static func webURL(fromURI text: String) -> URL? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map(String.init)
        guard parts.count == 3, parts[0].lowercased() == "spotify", kinds.contains(parts[1]), isID(parts[2]) else { return nil }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }

    /// Lieder und Folgen lassen sich mit Fortschritt anzeigen; Alben und Listen nur abspielen.
    public static func isSingle(_ uri: String) -> Bool {
        uri.hasPrefix("spotify:track:") || uri.hasPrefix("spotify:episode:")
    }

    private static func isID(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// Aufbau einer Audiokarte und einer Spotify-Karte (S-048, S-049): Cover links, Titel und
/// Künstler daneben, rechts der Knopf zum Abspielen, unten der Fortschrittsbalken. Die Fläche
/// zeichnet danach und prüft Klicks gegen dieselben Rechtecke.
public struct MediaCardLayout: Equatable, Sendable {
    public var cover: CGRect
    public var text: CGRect
    public var playButton: CGRect
    public var progress: CGRect

    public static let size = CGSize(width: 300, height: 84)
    public static let inset = 10.0
    public static let buttonSize = 32.0

    /// Rechtecke in Kartenkoordinaten (oben links 0, 0).
    public init(size: CGSize) {
        let i = Self.inset
        let coverSide = max(0, min(size.height - 2 * i, 72))
        cover = CGRect(x: i, y: i, width: coverSide, height: coverSide)
        let b = Self.buttonSize
        playButton = CGRect(x: size.width - i - b, y: (min(size.height, 84) - b) / 2, width: b, height: b)
        let textX = cover.maxX + i
        let textWidth = max(0, playButton.minX - i - textX)
        text = CGRect(x: textX, y: i, width: textWidth, height: max(0, size.height - 2 * i - 14))
        progress = CGRect(x: textX, y: size.height - i - 8, width: textWidth, height: 8)
    }

    /// Klickpunkt auf dem Balken → Anteil 0 bis 1. Etwas Spielraum nach oben und unten.
    public func fraction(at point: CGPoint) -> Double? {
        let hit = progress.insetBy(dx: -2, dy: -6)
        guard hit.contains(point), progress.width > 0 else { return nil }
        return min(1, max(0, Double((point.x - progress.minX) / progress.width)))
    }
}

extension CardGeometry {
    /// Linkkarte mit Vorschaubild: Bild oben, darunter Titel und Domain (S-047).
    public static let linkPreviewSize = CGSize(width: 260, height: 208)
    /// Höhe des Textteils unter dem Vorschaubild.
    public static let linkPreviewTextHeight = 64.0
}

extension Card {
    /// „spotify:track:…“, wenn die Karte ein Spotify-Link ist (S-049).
    public var spotifyURI: String? { kind == .link ? SpotifyLink.uri(for: linkURL) : nil }
    /// Audiokarte oder Spotify-Karte: beide haben einen Knopf zum Abspielen.
    public var isPlayable: Bool { kind == .audio || spotifyURI != nil }
}
