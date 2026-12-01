import AppKit
import SwiftData
import SwiftUI
import UserNotifications
import PinnwerkKit

// Pinnwerk
//   Pinnwerk                        die App
//   APP_STORE=<datei> Pinnwerk      andere Datenbank verwenden (Tests, Versuche), muss in /tmp liegen
//   APP_SNAPSHOT=<ordner> Pinnwerk  PNG jeder Snapshot-Seite in Hell und Dunkel speichern, dann beenden
//   APP_SEED=1 Pinnwerk             leere /tmp-Datenbank mit Beispieldaten füllen (tools/snap.sh)
//   Pinnwerk --selftest             Selbsttest auf einer /tmp-Datenbank, Ende mit 0 oder 1 (tools/selftest.sh)
//   Pinnwerk --bench                500-Karten-Messung auf einer /tmp-Datenbank (tools/bench.sh)
//   APP_GRID=1 Pinnwerk             4-pt-Raster und Layout-Proben über das Fenster legen

@main
struct PinnwerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())
    @ObservedObject private var menu = MenuState.shared

    var body: some Scene {
        Window("Pinnwerk", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
                .onOpenURL { ShareInbox.handle($0, model: model) }
        }
        .modelContainer(model.container)
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands { PinnwerkCommands(model: model, hasBoard: menu.hasBoard, selectedLink: menu.selectedLink,
                                            hasSelection: menu.hasSelection, selectionLocked: menu.selectionLocked,
                                            canGoUp: menu.canGoUp, arrowMode: menu.arrowMode, drawMode: menu.drawMode,
                                            inspectorOpen: menu.inspectorOpen, mindmapMode: menu.mindmapMode) }
        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Aus dem Terminal gestartet ist der Prozess noch keine Vordergrund-App.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // S-051: Klick auf eine Erinnerung öffnet ihr Board. Testläufe fassen die Zentrale nicht an.
        if !Store.isOverridden { UNUserNotificationCenter.current().delegate = self }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["card"] as? String, let id = UUID(uuidString: raw) else { return }
        await MainActor.run { AppModel.current?.revealCard(id) }
    }

    /// Auch bei offener App als Banner zeigen.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Das Ergebnis des Selbsttests wird nach normalem Beenden zum Exit-Code.
    func applicationWillTerminate(_ notification: Notification) {
        // S-013: alles sichern, bevor die App endet.
        AppModel.current?.flushSave()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Wo die Daten liegen: ~/Library/Application Support/Pinnwerk/Pinnwerk.store
enum Store {
    /// True, wenn APP_STORE woandershin zeigt (Tests, Snapshots, Beispieldaten).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            // Eine Testdatenbank darf nie die echten Daten treffen.
            precondition(path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/"),
                         "APP_STORE muss in /tmp liegen")
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "Pinnwerk", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "Pinnwerk.store")
    }

    /// Bilder liegen neben der Datenbank: im App-Ordner unter `Images/`,
    /// bei einer Testdatenbank in `<datei>-Images`, damit Tests sich nicht in die Quere kommen.
    static var imagesURL: URL {
        if isOverridden { return URL(fileURLWithPath: url.path + "-Images", isDirectory: true) }
        return url.deletingLastPathComponent().appending(path: "Images", directoryHint: .isDirectory)
    }

    /// Audiodateien (Phase 10c) ebenso: `Audio/` bzw. `<datei>-Audio`.
    static var audioURL: URL {
        if isOverridden { return URL(fileURLWithPath: url.path + "-Audio", isDirectory: true) }
        return url.deletingLastPathComponent().appending(path: "Audio", directoryHint: .isDirectory)
    }

    /// Einmalig vor einer Umstellung des Datenmodells (Schema 2 in Phase 9, Schema 3 in Phase 10a, Schema 4 in
    /// Phase 10b, Schema 5 in Phase 10c, Schema 6 in Phase 11, Schema 7 für den Papierkorb, Schema 8 für Hintergründe, Formen und Schriften): Kopie der alten Datenbank in „Sicherungen/Datenbank vor Schema N“.
    /// Die Umstellung geht nur vorwärts.
    static func copyBefore(schema version: Int) {
        guard !isOverridden else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let dir = url.deletingLastPathComponent().appending(path: "Sicherungen/Datenbank vor Schema \(version)", directoryHint: .isDirectory)
        guard !fm.fileExists(atPath: dir.path) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: url.path + suffix)
            if fm.fileExists(atPath: source.path) {
                try? fm.copyItem(at: source, to: dir.appending(path: source.lastPathComponent))
            }
        }
    }

    static func makeContainer() -> ModelContainer {
        copyBefore(schema: 8)
        do {
            return try PinnwerkStore.container(at: url)
        } catch {
            // Nichts löschen oder überschreiben: Die Datei bleibt unangetastet.
            fatalError("Die Datenbank unter \(url.path) konnte nicht geöffnet werden: \(error)")
        }
    }
}
