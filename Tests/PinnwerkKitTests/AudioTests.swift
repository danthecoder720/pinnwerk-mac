import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Phase 10c (Vorschau und Audio). Alle Datenbanken und Dateien liegen im Arbeitsspeicher
// oder in einem eigenen Ordner unter /tmp, nie bei den echten Daten. Kein Netzwerk.

private func audioTempDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pinnwerk-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// Eine kurze, stille WAV-Datei (8 kHz, 16 Bit, mono).
private func writeWAV(to url: URL, seconds: Double = 0.5) throws {
    let samples = Int(8000 * seconds)
    var data = Data()
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
    data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
    data.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
    data.append(Data(count: samples * 2))
    try data.write(to: url)
}

@MainActor
@Test("Eine Datenbank aus Schema 4 geht mit Schema 5 ohne Verlust auf")
func migratesV4Store() throws {
    let dir = try audioTempDir("Migration5")
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let boardID = UUID(), strokeID = UUID(), linkID = UUID()
    do {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let board = SchemaV4.Board(name: "Skizzen", sortIndex: 0)
        board.uid = boardID
        board.color = "sky"
        context.insert(board)
        let stroke = SchemaV4.Card(kind: .stroke, x: 1, y: 2, width: 30, height: 40)
        stroke.uid = strokeID
        stroke.pen = "marker"
        stroke.ink = Data([1, 2, 3, 4, 5, 6, 7, 8])
        stroke.color = "coral"
        let link = SchemaV4.Card(kind: .link, x: 100, y: 0)
        link.uid = linkID
        link.linkURL = "https://example.org"
        link.linkTitle = "Beispiel"
        for card in [stroke, link] { context.insert(card); card.board = board }
        try context.save()
    }
    let container = try PinnwerkStore.container(at: url)
    let context = container.mainContext
    let board = try #require(try context.fetch(FetchDescriptor<Board>()).first)
    #expect(board.uid == boardID && board.color == "sky" && board.cards.count == 2)
    let stroke = try #require(board.cards.first { $0.uid == strokeID })
    #expect(stroke.kind == .stroke && stroke.pen == "marker" && stroke.ink == Data([1, 2, 3, 4, 5, 6, 7, 8]) && stroke.color == "coral")
    let link = try #require(board.cards.first { $0.uid == linkID })
    #expect(link.linkURL == "https://example.org" && link.linkTitle == "Beispiel")
    #expect(board.cards.allSatisfy { $0.mediaFile == "" && $0.duration == 0 && $0.artist == "" })
    let audio = Card(kind: .audio, x: 0, y: 300, width: 300, height: 84)
    (audio.mediaFile, audio.duration, audio.artist, audio.text) = ("\(UUID().uuidString).mp3", 187, "Band", "Lied")
    context.insert(audio)
    audio.board = board
    try context.save()
    #expect(BoardTree.cardCount(of: board) == 2)
}

@Test("Spotify-Links werden erkannt, auch als spotify:-Adresse")
func spotifyLinks() {
    #expect(SpotifyLink.uri(for: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT") == "spotify:track:4cOdK2wGLETKBW3PvgPWqT")
    #expect(SpotifyLink.uri(for: "https://open.spotify.com/intl-de/album/1ATL5GLyefJaxhQzSPVrLX?si=abc") == "spotify:album:1ATL5GLyefJaxhQzSPVrLX")
    #expect(SpotifyLink.uri(for: "https://open.spotify.com/") == nil)
    #expect(SpotifyLink.uri(for: "https://open.spotify.com/user/xyz") == nil)
    #expect(SpotifyLink.uri(for: "https://example.org/track/abc") == nil)
    #expect(SpotifyLink.uri(for: "http://open.spotify.com/track/abc") == nil)
    #expect(SpotifyLink.webURL(fromURI: "spotify:track:4cOdK2wGLETKBW3PvgPWqT")?.absoluteString
            == "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT")
    #expect(SpotifyLink.webURL(fromURI: "spotify:track:../x") == nil)
    #expect(SpotifyLink.webURL(fromURI: "spotify:foo:abc") == nil)
    #expect(SpotifyLink.isSingle("spotify:track:a") && !SpotifyLink.isSingle("spotify:album:a"))
}

@Test("Audiokarte: Cover, Text, Knopf und Balken liegen ohne Überlappung")
func mediaLayout() {
    let layout = MediaCardLayout(size: MediaCardLayout.size)
    #expect(layout.cover == CGRect(x: 10, y: 10, width: 64, height: 64))
    #expect(layout.playButton.maxX == 290 && !layout.playButton.intersects(layout.text))
    #expect(layout.text.minX > layout.cover.maxX && layout.progress.minX == layout.text.minX)
    #expect(layout.fraction(at: CGPoint(x: layout.progress.minX, y: layout.progress.midY)) == 0)
    #expect(layout.fraction(at: CGPoint(x: layout.progress.maxX + 1, y: layout.progress.midY)) == 1)
    #expect(abs((layout.fraction(at: CGPoint(x: layout.progress.midX, y: layout.progress.midY)) ?? 0) - 0.5) < 0.001)
    #expect(layout.fraction(at: CGPoint(x: layout.progress.midX, y: 20)) == nil)
    #expect(AudioStore.timeText(187.9) == "3:07" && AudioStore.timeText(3723) == "1:02:03" && AudioStore.timeText(-4) == "0:00")
}

@Test("Audio wird kopiert, Fremdes abgelehnt, Verwaistes gefunden")
func audioStore() throws {
    let dir = try audioTempDir("Audio")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = AudioStore(directory: dir.appending(path: "Audio", directoryHint: .isDirectory))
    let source = dir.appending(path: "Lagerfeuer.wav")
    try writeWAV(to: source)
    let name = try store.importFile(at: source)
    #expect(store.exists(name) && name.hasSuffix(".wav") && ImageStore.isOwnFileName(name))
    try FileManager.default.removeItem(at: source)
    #expect(store.exists(name))
    let text = dir.appending(path: "notiz.txt")
    try Data("x".utf8).write(to: text)
    #expect(throws: AudioStore.ImportError.notAudio) { try store.importFile(at: text) }
    #expect(AudioStore.isSupportedAudio(URL(fileURLWithPath: "/x/lied.MP3")))
    #expect(!AudioStore.isSupportedAudio(URL(fileURLWithPath: "/x/bild.png")))
    let other = try store.duplicate(store.fileURL(name))
    #expect(store.orphans(referenced: [name]).map(\.lastPathComponent) == [other])
}

@MainActor
@Test("Sicherung: Audiodateien, Linkvorschau und Künstler kommen mit")
func backupKeepsAudio() throws {
    let dir = try audioTempDir("BackupAudio")
    defer { try? FileManager.default.removeItem(at: dir) }
    let images = ImageStore(directory: dir.appending(path: "Bilder", directoryHint: .isDirectory))
    let audio = AudioStore(directory: dir.appending(path: "Audio", directoryHint: .isDirectory))
    let wav = dir.appending(path: "Ton.wav")
    try writeWAV(to: wav)
    let audioName = try audio.importFile(at: wav)
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let board = Board(name: "Musik", sortIndex: 0)
    context.insert(board)
    let card = Card(kind: .audio, x: 0, y: 0, width: 300, height: 84)
    (card.mediaFile, card.duration, card.artist, card.text) = (audioName, 0.5, "Wir", "Ton")
    let link = Card(kind: .link, x: 0, y: 200)
    (link.linkURL, link.imageFile) = ("https://example.org", "\(UUID().uuidString).png")
    for c in [card, link] { context.insert(c); c.board = board }
    try context.save()
    let manifest = try Backup.manifest(from: context)
    #expect(manifest.version == Backup.formatVersion && manifest.audioFiles == [audioName] && manifest.imageFiles.contains(link.imageFile))
    let file = dir.appending(path: "Test.pinnwerk-backup")
    try Backup.write(manifest, images: images, audio: audio, to: file)
    let opened = try Backup.open(file)
    defer { opened.discard() }
    #expect(opened.availableAudio == [audioName])
    let mapping = try Backup.copyAudio(of: opened, into: audio)
    #expect(mapping.count == 1 && mapping[audioName] != audioName)
    let result = try Backup.apply(opened.manifest, imageMapping: [:], audioMapping: mapping, mode: .add, in: context)
    let copy = try #require(CardHistory.board(result.boardIDs[0], in: context))
    let restored = try #require(copy.cards.first { $0.kind == .audio })
    #expect(restored.mediaFile == mapping[audioName] && audio.exists(restored.mediaFile))
    #expect(restored.artist == "Wir" && restored.text == "Ton" && restored.duration == 0.5)
    // Das Vorschaubild fehlte in der Sicherung: die Linkkarte zeigt dann keines.
    #expect(copy.cards.first { $0.kind == .link }?.imageFile == "")
}
