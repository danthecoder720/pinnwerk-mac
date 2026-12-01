import AppKit
import SwiftUI
import PinnwerkKit

// Automatische Sicherung (S-056, S-057): einmal am Tag beim Start oder, wenn Pinnwerk über
// Mitternacht offen bleibt, stündlich geprüft. Ordner und Schalter in den Einstellungen.
// Testläufe (APP_STORE) lesen und schreiben keine Einstellungen und sichern nie von selbst.

extension Store {
    /// Standardordner: „Sicherungen“ neben der Datenbank (dort liegen auch die Sicherungen
    /// vor „Ersetzen“). Bei einer Testdatenbank `<datei>-Sicherungen`.
    static var defaultAutoBackupFolder: URL { automaticBackupsURL }
}

extension AppModel {
    private static let folderKey = "autoBackupFolder"
    private static let enabledKey = "autoBackupEnabled"

    /// Der gewählte Ordner. Testläufe nehmen immer den Testordner neben der Testdatenbank.
    var autoBackupFolder: URL {
        get {
            _ = autoBackupSettingsVersion
            guard !Store.isOverridden, let path = UserDefaults.standard.string(forKey: Self.folderKey), !path.isEmpty else {
                return Store.defaultAutoBackupFolder
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            guard !Store.isOverridden else { return }
            let isDefault = newValue.standardizedFileURL.path == Store.defaultAutoBackupFolder.standardizedFileURL.path
            UserDefaults.standard.set(isDefault ? nil : newValue.path, forKey: Self.folderKey)
            autoBackupSettingsVersion += 1
        }
    }

    var autoBackupIsDefaultFolder: Bool {
        autoBackupFolder.standardizedFileURL.path == Store.defaultAutoBackupFolder.standardizedFileURL.path
    }

    /// An, solange man es nicht ausschaltet. Testläufe: aus.
    var autoBackupEnabled: Bool {
        get {
            _ = autoBackupSettingsVersion
            guard !Store.isOverridden else { return false }
            return UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        }
        set {
            guard !Store.isOverridden else { return }
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            autoBackupSettingsVersion += 1
            if newValue { runAutoBackup() }
        }
    }

    /// Beim Start: sofort prüfen, danach stündlich.
    func startAutoBackup() {
        runAutoBackup()
        autoBackupTimer?.invalidate()
        autoBackupTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runAutoBackup() }
        }
    }

    /// Sichert, wenn heute noch keine automatische Sicherung im Ordner liegt (`force`: immer).
    /// „Jetzt sichern“ ruft es mit `force` auf und meldet das Ergebnis.
    func runAutoBackup(force: Bool = false, folder: URL? = nil, now: Date = .now, completion: ((AutoBackup.Outcome) -> Void)? = nil) {
        guard force || autoBackupEnabled, !autoBackupRunning else { return }
        flushSave()
        guard let manifest = try? Backup.manifest(from: container.mainContext) else { return }
        // Ohne Boards gibt es nichts zu sichern; eine leere Sicherung würde nur Platz kosten.
        guard force || !manifest.boards.isEmpty else { return }
        let target = folder ?? autoBackupFolder
        let images = self.images, audio = self.audio
        let testRun = Store.isOverridden
        autoBackupRunning = true
        if force { busy = "Sicherung wird erstellt …" }
        Task {
            let outcome = await Task.detached(priority: .utility) {
                AutoBackup.run(manifest, images: images, audio: audio, folder: target, force: force, now: now) { old in
                    // Alte Sicherungen in den Papierkorb des Macs, Testläufe räumen direkt weg.
                    if testRun { try? FileManager.default.removeItem(at: old) }
                    else { try? FileManager.default.trashItem(at: old, resultingItemURL: nil) }
                }
            }.value
            autoBackupRunning = false
            if force { busy = nil }
            autoBackupSettingsVersion += 1
            switch outcome {
            case .written(let url):
                autoBackupStatus = nil
                if force { showNotice("Sicherung gespeichert", reveal: url) }
            case .notDue:
                break
            case .folderMissing:
                autoBackupStatus = "Der Ordner „\(target.lastPathComponent)“ ist nicht erreichbar. Ist die Festplatte angeschlossen?"
                showNotice("Automatische Sicherung nicht möglich: Der Ordner „\(target.lastPathComponent)“ ist nicht erreichbar.")
            case .failed:
                autoBackupStatus = "Die letzte Sicherung ist fehlgeschlagen. Ist im Ordner genug Platz?"
                showNotice("Die automatische Sicherung ist fehlgeschlagen. Ist im Ordner genug Platz?")
            }
            completion?(outcome)
        }
    }

    /// Ordner wählen (z. B. auf einer externen Festplatte).
    func chooseAutoBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = autoBackupFolder
        panel.prompt = "Wählen"
        panel.message = "Wähle den Ordner für die tägliche Sicherung."
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.autoBackupFolder = url
                self.autoBackupStatus = nil
                self.runAutoBackup()
            }
        }
    }

    /// Wiederherstellen aus der Liste: dasselbe Sheet wie „Sicherung importieren“.
    func restoreAutoBackup(_ url: URL) {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
        Task { await openBackup(url) }
    }
}

/// Das Einstellungsfenster (⌘,). Ein Tab „Sicherung“.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Allgemein", systemImage: "gearshape") {
                GeneralSettings()
            }
            Tab("Sicherung", systemImage: "externaldrive.badge.timemachine") {
                BackupSettings()
            }
        }
        .frame(width: 560)
        .fitsContent()
        .noInitialFocus()
    }
}

/// Tab „Allgemein“: Schnell-Notiz (S-071) und Teilen-Menü (S-072).
struct GeneralSettings: View {
    @State private var quickNote = QuickNote.enabled

    var body: some View {
        Form {
            Section {
                Toggle("Schnell-Notiz mit \(QuickNote.shortcutText)", isOn: $quickNote)
                    .onChange(of: quickNote) { QuickNote.enabled = quickNote }
            } footer: {
                Text("Das Kürzel öffnet von jeder App aus ein kleines Fenster. Der Text landet in „Unsortiert“ des zuletzt gezeigten Boards.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                LabeledContent("Teilen-Menü") {
                    Button("Erweiterungen öffnen …") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")!)
                    }
                }
            } footer: {
                Text("„An Pinnwerk senden“ erscheint im Teilen-Menü von Safari, Fotos und dem Finder. Falls nicht, schalte es in den Systemeinstellungen unter Erweiterungen ein.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}

struct BackupSettings: View {
    @Environment(AppModel.self) private var model
    @State private var entries: [AutoBackup.Entry] = []

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Täglich automatisch sichern", isOn: Binding(get: { model.autoBackupEnabled },
                                                                  set: { model.autoBackupEnabled = $0 }))
                LabeledContent("Ordner") {
                    HStack(spacing: Space.sm) {
                        Text(displayPath(model.autoBackupFolder))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(model.autoBackupFolder.path)
                        Button("Ändern …") { model.chooseAutoBackupFolder() }
                    }
                }
                if !model.autoBackupIsDefaultFolder {
                    LabeledContent("") {
                        Button("Standardordner verwenden") {
                            model.autoBackupFolder = Store.defaultAutoBackupFolder
                            model.autoBackupStatus = nil
                        }
                        .buttonStyle(.link)
                    }
                }
                if let status = model.autoBackupStatus {
                    Label(status, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text("Pinnwerk sichert einmal am Tag alle Boards mit Bildern und Audio. Es behält die letzten \(AutoBackup.keep) automatischen Sicherungen; ältere kommen in den Papierkorb des Macs.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Sicherungen in diesem Ordner") {
                if entries.isEmpty {
                    Text("Noch keine Sicherung")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries.prefix(20)) { entry in
                        BackupEntryRow(entry: entry)
                    }
                }
                HStack {
                    Button("Jetzt sichern") {
                        model.runAutoBackup(force: true) { _ in reload() }
                    }
                    .disabled(model.autoBackupRunning)
                    if model.autoBackupRunning { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Im Finder zeigen") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.autoBackupFolder])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: model.autoBackupFolder.path))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onChange(of: model.autoBackupSettingsVersion) { reload() }
    }

    private func reload() { entries = AutoBackup.entries(in: model.autoBackupFolder) }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }
}

private struct BackupEntryRow: View {
    @Environment(AppModel.self) private var model
    let entry: AutoBackup.Entry

    var body: some View {
        HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.date.formatted(date: .complete, time: .shortened))
                Text("\(entry.isAutomatic ? "Automatisch" : entry.url.deletingPathExtension().lastPathComponent) · \(entry.size.formatted(.byteCount(style: .file)))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: Space.sm)
            Button("Wiederherstellen …") { model.restoreAutoBackup(entry.url) }
                .help("Boards aus dieser Sicherung hinzufügen oder alle Boards ersetzen")
        }
        .contextMenu {
            Button("Wiederherstellen …") { model.restoreAutoBackup(entry.url) }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        }
    }
}
