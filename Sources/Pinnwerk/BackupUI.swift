import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PinnwerkKit

// Sicherung exportieren und importieren (S-027, S-028).
// Das Packen und Entpacken läuft im Hintergrund; nur das Lesen und Schreiben der
// Datenbank geschieht auf dem Hauptthread. Vor „Ersetzen“ legt die App selbst eine
// Sicherung des aktuellen Stands an.

extension UTType {
    /// In Info.plist als eigener Dateityp angemeldet, damit der Finder die Datei erkennt.
    static let pinnwerkBackup = UTType(exportedAs: "com.danielhengst.pinnwerk.backup", conformingTo: .data)
}

/// Ein geöffnetes, geprüftes Sicherungs-Archiv, für das das Sheet „Sicherung importieren“ offen ist.
struct ImportRequest: Identifiable {
    let id = UUID()
    let opened: Backup.Opened
    /// Dateiname ohne Endung, z. B. „Pinnwerk-Sicherung 2026-11-29“.
    let name: String
    /// Boards, die jetzt in der App sind (für den Satz bei „Ersetzen“).
    let currentBoards: Int
    /// Vorauswahl im Sheet. Immer „Hinzufügen“, nur Snapshots zeigen auch „Ersetzen“.
    var startMode: Backup.Mode = .add
}

/// Was das Sheet gerade zeigt.
enum ImportPhase: Equatable {
    case choosing
    case copying(done: Int, total: Int)
    case writing
}

/// Wo Pinnwerk die Sicherungen vor „Ersetzen“ ablegt: neben der Datenbank im Ordner
/// „Sicherungen“, bei einer Testdatenbank in `<datei>-Sicherungen`.
extension Store {
    static var automaticBackupsURL: URL {
        if isOverridden { return URL(fileURLWithPath: url.path + "-Sicherungen", isDirectory: true) }
        return url.deletingLastPathComponent().appending(path: "Sicherungen", directoryHint: .isDirectory)
    }
}

extension AppModel {
    private static let notBackupText = "Diese Datei ist keine Pinnwerk-Sicherung oder sie ist beschädigt. Es wurde nichts verändert."

    // MARK: Exportieren

    /// „Sicherung exportieren …“: Sichern-Dialog mit Vorschlag für den Namen.
    func chooseBackupDestination() {
        guard let window = canvas?.window ?? NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pinnwerkBackup]
        panel.nameFieldStringValue = Backup.suggestedName()
        panel.message = "Pinnwerk sichert alle Boards mit ihren Bildern in eine Datei."
        panel.prompt = "Sichern"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.exportBackup(to: url) }
            }
        }
    }

    /// Schreibt alle Boards nach `url`. Dauert es länger als eine halbe Sekunde,
    /// erscheint „Sicherung wird erstellt …“ mit Fortschrittsanzeige.
    @discardableResult
    func exportBackup(to url: URL) async -> Bool {
        flushSave()
        guard let manifest = try? Backup.manifest(from: container.mainContext) else {
            showNotice("Die Sicherung konnte nicht erstellt werden.")
            return false
        }
        let images = self.images, audio = self.audio
        let ok = await withBusy("Sicherung wird erstellt …") {
            await Task.detached(priority: .userInitiated) {
                (try? Backup.write(manifest, images: images, audio: audio, to: url)) != nil
            }.value
        }
        if ok {
            showNotice("Sicherung gespeichert", reveal: url)
        } else {
            showNotice("Die Sicherung konnte nicht gespeichert werden. Ist auf dem Ziel genug Platz?")
        }
        return ok
    }

    /// Zeigt `text` als laufende Arbeit an, wenn `work` länger als 0,5 s dauert.
    private func withBusy<T>(_ text: String, _ work: () async -> T) async -> T {
        let token = UUID()
        busyToken = token
        let show = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled, self?.busyToken == token { self?.busy = text }
        }
        let result = await work()
        show.cancel()
        if busyToken == token {
            busy = nil
            busyToken = nil
        }
        return result
    }

    // MARK: Importieren

    /// „Sicherung importieren …“: Öffnen-Dialog, danach das Sheet.
    func chooseBackupToImport() {
        guard let window = canvas?.window ?? NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pinnwerkBackup]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Öffnen"
        panel.message = "Wähle eine Pinnwerk-Sicherung."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.openBackup(url) }
            }
        }
    }

    /// Entpackt und prüft die Datei im Hintergrund. Ist sie in Ordnung, öffnet sich das Sheet;
    /// sonst erscheint ein Hinweis, und es wurde nichts verändert.
    @discardableResult
    func openBackup(_ url: URL) async -> ImportRequest? {
        let result = await withBusy("Sicherung wird geöffnet …") {
            await Task.detached(priority: .userInitiated) { () -> Result<Backup.Opened, Backup.BackupError> in
                do { return .success(try Backup.open(url)) } catch let error as Backup.BackupError {
                    return .failure(error)
                } catch { return .failure(.notABackup) }
            }.value
        }
        switch result {
        case .success(let opened):
            let request = ImportRequest(opened: opened, name: url.deletingPathExtension().lastPathComponent,
                                        currentBoards: topBoards().count)
            importPhase = .choosing
            importRequest = request
            return request
        case .failure(.newerVersion):
            showNotice("Diese Sicherung stammt aus einer neueren Pinnwerk-Version. Es wurde nichts verändert.")
        case .failure:
            showNotice(Self.notBackupText)
        }
        return nil
    }

    /// Das Sheet wurde geschlossen, ohne einzulesen.
    func cancelImport() {
        importCancelled = true
        if importPhase == .choosing || importPhase == nil {
            importRequest?.opened.discard()
            importRequest = nil
            importPhase = nil
        }
    }

    /// „Hinzufügen“ oder „Ersetzen“. Bei „Ersetzen“ zuerst eine Sicherung des aktuellen Stands.
    /// Bis die Datenbank geschrieben wird, lässt sich abbrechen; dann bleibt alles, wie es war.
    @discardableResult
    func performImport(_ request: ImportRequest, mode: Backup.Mode) async -> Bool {
        importCancelled = false
        canvas?.endEditing()
        flushSave()
        var safety: URL?
        if mode == .replace {
            importPhase = .writing
            let folder = Store.automaticBackupsURL
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
                                                     timeZone: .current, calendar: .current))
            let target = folder.appending(path: "Vor dem Ersetzen \(stamp).\(Backup.fileExtension)")
            guard await exportSilently(to: target) else {
                importPhase = .choosing
                showNotice("Der aktuelle Stand konnte nicht gesichert werden. Es wurde nichts verändert.")
                return false
            }
            safety = target
        }
        let opened = request.opened
        let images = self.images
        let total = opened.availableImages.count
        importPhase = .copying(done: 0, total: total)
        let flag = CancelFlag()
        let watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if self?.importCancelled == true { flag.cancel() }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        let report: @Sendable (Int, Int) -> Void = { [weak self] done, total in
            Task { @MainActor in
                if case .copying = self?.importPhase { self?.importPhase = .copying(done: done, total: total) }
            }
        }
        let audio = self.audio
        let copied = await Task.detached(priority: .userInitiated) { () -> ([String: String], [String: String])? in
            guard let imageMap = try? Backup.copyImages(of: opened, into: images, progress: report, isCancelled: { flag.isCancelled }) else { return nil }
            guard let sounds = try? Backup.copyAudio(of: opened, into: audio, isCancelled: { flag.isCancelled }) else {
                Backup.removeCopies(imageMap, from: images)
                return nil
            }
            return (imageMap, sounds)
        }.value
        watcher.cancel()
        guard let (mapping, audioMapping) = copied else {
            importPhase = .choosing
            if importCancelled { finishImportSheet(opened) }
            return false
        }
        importPhase = .writing
        canvas?.show(nil)
        let result: Backup.Result
        do {
            result = try Backup.apply(opened.manifest, imageMapping: mapping, audioMapping: audioMapping, mode: mode, in: container.mainContext)
        } catch {
            Backup.removeCopies(mapping, from: images)
            for name in audioMapping.values { try? FileManager.default.removeItem(at: audio.fileURL(name)) }
            finishImportSheet(opened)
            selectedBoard = topBoards().first?.uid
            showNotice("Die Sicherung konnte nicht eingelesen werden. Es wurde nichts verändert.")
            return false
        }
        // Schritte zum Widerrufen beziehen sich auf Karten, die es so nicht mehr gibt.
        canvas?.undoManager?.removeAllActions()
        finishImportSheet(opened)
        selectedBoard = result.boardIDs.first ?? topBoards().first?.uid
        let count = result.boards == 1 ? "1 Board importiert" : "\(result.boards) Boards importiert"
        if let safety {
            showNotice("\(count). Der vorherige Stand ist gesichert.", reveal: safety)
        } else {
            showNotice(count)
        }
        return true
    }

    private func finishImportSheet(_ opened: Backup.Opened) {
        opened.discard()
        importRequest = nil
        importPhase = nil
    }

    /// Sicherung ohne Hinweis, für den Stand vor „Ersetzen“.
    private func exportSilently(to url: URL) async -> Bool {
        guard let manifest = try? Backup.manifest(from: container.mainContext) else { return false }
        let images = self.images, audio = self.audio
        return await Task.detached(priority: .userInitiated) {
            (try? Backup.write(manifest, images: images, audio: audio, to: url)) != nil
        }.value
    }
}

/// Abbrechen-Signal für die Arbeit im Hintergrund.
nonisolated final class CancelFlag: @unchecked Sendable {
    // Geschützt durch das Lock, gelesen aus dem Hintergrund, gesetzt vom Hauptthread.
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

/// Sheet „Sicherung importieren“: Zusammenfassung, Wahl zwischen „Boards hinzufügen“
/// (Standard) und „Alle Boards ersetzen“, dann der Knopf mit genau dieser Handlung.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    let request: ImportRequest
    @State private var mode: Mode = .add

    enum Mode: Hashable { case add, replace }

    private var manifest: Backup.Manifest { request.opened.manifest }
    private var missingImages: Int { manifest.imageFiles.subtracting(request.opened.availableImages).count }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Sicherung importieren")
                .font(.headline)
            Text("„\(request.name)“ enthält \(Self.boards(manifest.boards.count)) mit \(Self.cards(manifest.cardCount)).")
                .fixedSize(horizontal: false, vertical: true)
            if missingImages > 0 {
                Label(missingImages == 1 ? "1 Bild fehlt in der Sicherung. Die Karte zeigt „Bild fehlt“."
                      : "\(missingImages) Bilder fehlen in der Sicherung. Die Karten zeigen „Bild fehlt“.",
                      systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Importieren als", selection: $mode) {
                Text("Boards hinzufügen").tag(Mode.add)
                Text("Alle Boards ersetzen").tag(Mode.replace)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .disabled(isWorking)
            .accessibilityLabel("Importieren als")
            if mode == .replace {
                // Nur das Symbol in Orange: oranger Text wäre auf Weiß schlecht lesbar.
                Label {
                    Text(replaceText).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            progress
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { model.cancelImport() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.importPhase == .writing)
                Button(mode == .add ? "Hinzufügen" : "Ersetzen", role: mode == .replace ? .destructive : nil) {
                    Task { await model.performImport(request, mode: mode == .add ? .add : .replace) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isWorking)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .onAppear { mode = request.startMode == .add ? .add : .replace }
    }

    private var isWorking: Bool { model.importPhase != .choosing && model.importPhase != nil }

    @ViewBuilder
    private var progress: some View {
        switch model.importPhase {
        case .copying(let done, let total) where total > 0:
            ProgressView(value: Double(done), total: Double(total)) {
                Text("Bilder werden importiert … \(done) von \(total)")
            }
        case .writing, .copying:
            ProgressView { Text("Boards werden eingelesen …") }
                .progressViewStyle(.linear)
        default:
            EmptyView()
        }
    }

    private var replaceText: String {
        let n = request.currentBoards
        let boards = n == 1 ? "Dein aktuelles Board wird" : "Deine \(n) aktuellen Boards werden"
        return "\(boards) ersetzt. Pinnwerk legt vorher automatisch eine Sicherung an."
    }

    static func boards(_ n: Int) -> String { n == 1 ? "1 Board" : "\(n) Boards" }
    static func cards(_ n: Int) -> String { n == 1 ? "1 Karte" : "\(n) Karten" }
}
