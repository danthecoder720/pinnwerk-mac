import AVFoundation
import AppKit
import PinnwerkKit

/// Spielt Audiokarten ab (AVFoundation) und steuert bei Spotify-Karten die Spotify-App über
/// Apple Events (S-048, S-049). Es spielt immer nur eine Karte. Pinnwerk spielt Spotify nicht
/// selbst ab: Die Spotify-App spielt, die Karte zeigt nur an und schickt ▶︎ und ⏸.
@MainActor final class MediaPlayer: NSObject, AVAudioPlayerDelegate {
    struct State: Equatable {
        var card: UUID
        var playing: Bool
        var position: Double
        var duration: Double
    }

    enum SpotifyError: Error, Equatable {
        /// macOS hat die Steuerung von Spotify nicht erlaubt (Fehler -1743).
        case notPermitted
        case failed(String)
    }

    private(set) var state: State?
    /// Die Karte zeigt sich neu (Fortschritt, ▶︎/⏸).
    var onChange: ((UUID) -> Void)?
    var onNotice: ((String) -> Void)?
    /// Spotify hat Künstler und Länge verraten; die Karte merkt sie sich.
    var onSpotifyInfo: ((UUID, String, Double) -> Void)?

    /// Führt ein AppleScript aus. Der Selbsttest ersetzt das, damit kein echtes Spotify startet.
    var runScript: (String) async -> Result<String, SpotifyError> = { await MediaPlayer.osascript($0) }
    var spotifyInstalled: () -> Bool = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: MediaPlayer.spotifyID) != nil
    }
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Der Selbsttest schaltet den Ton ab: Die Datei wird geöffnet, aber leise abgespielt.
    var volume: Float = 1

    static let spotifyID = "com.spotify.client"
    private var audio: AVAudioPlayer?
    private var spotifyURI: String?
    /// Hat Spotify das gewünschte Lied schon gemeldet? Danach heißt ein anderes Lied: Man
    /// hat in Spotify gewechselt, die Karte spielt nicht mehr.
    private var spotifyMatched = false
    private var timer: Timer?
    private var polling = false

    var playingCard: UUID? { state?.playing == true ? state?.card : nil }

    // MARK: Audiodateien (S-048)

    func toggleAudio(card: UUID, url: URL, at fraction: Double? = nil) {
        if state?.card == card, let audio {
            if let fraction {
                audio.currentTime = fraction * audio.duration
                if !audio.isPlaying { audio.play() }
            } else if audio.isPlaying {
                audio.pause()
            } else {
                audio.play()
            }
            sync()
            return
        }
        stop()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = volume
            player.prepareToPlay()
            if let fraction { player.currentTime = fraction * player.duration }
            guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
            audio = player
            state = State(card: card, playing: true, position: player.currentTime, duration: player.duration)
            startTimer(interval: 0.2)
            onChange?(card)
        } catch {
            onNotice?("Diese Audiodatei lässt sich nicht abspielen.")
        }
    }

    private func sync() {
        guard let audio, var state else { return }
        state.playing = audio.isPlaying
        state.position = audio.currentTime
        state.duration = audio.duration
        if state != self.state {
            self.state = state
            onChange?(state.card)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            guard let audio = self.audio, ObjectIdentifier(audio) == finished, let card = self.state?.card else { return }
            self.state?.playing = false
            self.state?.position = 0
            audio.currentTime = 0
            self.timer?.invalidate()
            self.onChange?(card)
        }
    }

    // MARK: Spotify (S-049)

    func toggleSpotify(card: UUID, uri: String, webURL: URL, at fraction: Double? = nil) {
        guard spotifyInstalled() else {
            openURL(webURL)
            onNotice?("Spotify ist nicht installiert. Der Link ist im Browser aufgegangen.")
            return
        }
        if state?.card == card, spotifyURI == uri {
            if let fraction, let duration = state?.duration, duration > 0 {
                send("set player position to \(Int(fraction * duration))")
                state?.position = fraction * duration
            } else {
                let playing = state?.playing == true
                send(playing ? "pause" : "play")
                state?.playing = !playing
            }
            if state?.playing == true { startTimer(interval: 1) }
            onChange?(card)
            return
        }
        stop()
        spotifyURI = uri
        spotifyMatched = false
        state = State(card: card, playing: true, position: 0, duration: 0)
        send("play track \"\(uri)\"")
        startTimer(interval: 1)
        onChange?(card)
    }

    private func send(_ command: String) {
        let script = "tell application id \"\(Self.spotifyID)\" to \(command)"
        Task {
            if case .failure(let error) = await runScript(script) { spotifyFailed(error) }
        }
    }

    private func spotifyFailed(_ error: SpotifyError) {
        guard let card = state?.card, spotifyURI != nil else { return }
        state?.playing = false
        timer?.invalidate()
        onChange?(card)
        switch error {
        case .notPermitted:
            onNotice?("Pinnwerk darf Spotify nicht steuern. Erlaube es in den Systemeinstellungen unter Datenschutz & Sicherheit > Automation.")
        case .failed:
            onNotice?("Spotify hat nicht geantwortet.")
        }
    }

    /// Fragt Spotify jede Sekunde: Zustand, Lied, Künstler, Stelle, Länge.
    private func pollSpotify() {
        guard !polling, let uri = spotifyURI, let card = state?.card else { return }
        polling = true
        Task {
            let result = await runScript(Self.statusScript)
            polling = false
            guard spotifyURI == uri, state?.card == card else { return }
            switch result {
            case .failure(let error): spotifyFailed(error)
            case .success(let output): applySpotifyStatus(output, card: card, uri: uri)
            }
        }
    }

    func applySpotifyStatus(_ output: String, card: UUID, uri: String) {
        let parts = output.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 5 else {
            if output.hasPrefix("stopped") { state?.playing = false; timer?.invalidate(); onChange?(card) }
            return
        }
        let playing = parts[0] == "playing"
        let track = parts[1]
        let position = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        let duration = (Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0) / 1000
        var new = state ?? State(card: card, playing: false, position: 0, duration: 0)
        if SpotifyLink.isSingle(uri) {
            if track == uri {
                spotifyMatched = true
                new.position = position
                new.duration = duration
                new.playing = playing
                if !parts[2].isEmpty { onSpotifyInfo?(card, parts[2], duration) }
            } else if spotifyMatched {
                // In Spotify läuft inzwischen etwas anderes.
                new.playing = false
            }
        } else {
            new.playing = playing
            new.position = position
            new.duration = duration
        }
        if new != state {
            state = new
            onChange?(card)
        }
        if !new.playing && spotifyMatched { timer?.invalidate() }
    }

    static let statusScript = """
    if application id "com.spotify.client" is running then
        tell application id "com.spotify.client"
            set t to current track
            return (player state as string) & "|" & (id of t) & "|" & (artist of t) & "|" & (player position as string) & "|" & ((duration of t) as string)
        end tell
    else
        return "stopped"
    end if
    """

    /// AppleScript im Hintergrund über /usr/bin/osascript, damit die Fläche nie wartet.
    nonisolated static func osascript(_ script: String) async -> Result<String, SpotifyError> {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            do { try process.run() } catch { return .failure(.failed(error.localizedDescription)) }
            let output = out.fileHandleForReading.readDataToEndOfFile()
            let errors = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let message = String(decoding: errors, as: UTF8.self)
            if process.terminationStatus == 0 { return .success(text) }
            return .failure(message.contains("-1743") ? .notPermitted : .failed(message))
        }.value
    }

    // MARK: Gemeinsam

    /// Hält an und vergisst die Karte. Bei Spotify wird Spotify angehalten.
    func stop() {
        timer?.invalidate()
        timer = nil
        let card = state?.card
        if let audio {
            audio.stop()
            self.audio = nil
        }
        if spotifyURI != nil, state?.playing == true { send("pause") }
        spotifyURI = nil
        state = nil
        if let card { onChange?(card) }
    }

    /// Eine Karte verschwindet (gelöscht, in ein anderes Board): Spielt sie, hält sie an.
    func cardRemoved(_ id: UUID) {
        if state?.card == id { stop() }
    }

    private func startTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.audio != nil { self.sync() } else { self.pollSpotify() }
            }
        }
    }

    /// Für den Selbsttest: einen Zustand vorgeben, ohne dass etwas spielt.
    func inject(_ state: State?) {
        let old = self.state?.card
        self.state = state
        if let old, old != state?.card { onChange?(old) }
        if let card = state?.card { onChange?(card) }
    }
}
