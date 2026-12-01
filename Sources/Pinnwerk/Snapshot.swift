import AppKit
import IOKit.pwr_mgt
import SwiftUI
import PinnwerkKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Pinnwerk.app/Contents/MacOS/Pinnwerk
/// writes <page>-light.png and <page>-dark.png for every SnapshotPage, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=board,board-leer limits the pages.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static func runIfRequested(model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Der Messlauf macht sein eigenes Foto (Bench.swift).
        guard !Bench.requested else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in SnapshotPage.allCases where only?.contains(page.rawValue) ?? true {
                    page.prepare(model)
                    try? await Task.sleep(for: .seconds(0.8))
                    // Ein Dialog ist ein eigenes Fenster: dann ihn fotografieren.
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    if page == .einstellungenSicherung, let settings = SnapshotPage.settingsWindow {
                        capture(to: "\(dir)/\(page.rawValue)-\(mode).png", window: settings)
                    } else if page == .schnellNotiz, let panel = QuickNote.shared.panel {
                        capture(to: "\(dir)/\(page.rawValue)-\(mode).png", window: panel)
                    } else if let main, main.attachedSheet != nil {
                        captureRegion(of: main, to: "\(dir)/\(page.rawValue)-\(mode).png")
                    } else {
                        capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
                    }
                    page.reset(model)
                    try? await Task.sleep(for: .seconds(0.4))
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Fotografiert den Bildschirmbereich des Fensters, damit ein Dialog darüber mit drauf ist.
    /// Das Fenster ist dabei vorn; nur sein eigener Bereich wird aufgenommen.
    static func captureRegion(of window: NSWindow, to path: String) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        guard let screen = window.screen ?? NSScreen.main else { return }
        let f = window.frame
        let top = screen.frame.maxY - f.maxY
        try? FileManager.default.removeItem(atPath: path)
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-R", "\(Int(f.minX)),\(Int(top)),\(Int(f.width)),\(Int(f.height))", path]
        try? shot.run()
        shot.waitUntilExit()
        print(FileManager.default.fileExists(atPath: path) ? "SNAPSHOT \(path)" : "SNAPSHOT fehlgeschlagen \(path)")
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}

/// Die Seiten, die Snapshot-Läufe fotografieren (Namen wie unter „Screens:“ in docs/STORIES.md).
enum SnapshotPage: String, CaseIterable {
    case boardKarten = "board-karten"
    case karteAusgewaehlt = "karte-ausgewaehlt"
    case karteBearbeiten = "karte-bearbeiten"
    case boardZoom25 = "board-zoom-25"
    case boardLeer = "board-leer"
    case sidebar = "sidebar"
    case loeschenDialog = "loeschen-dialog"
    case boardBilder = "board-bilder"
    case bildAusgewaehlt = "bild-ausgewaehlt"
    case linkDialog = "link-dialog"
    case linkDialogFehler = "link-dialog-fehler"
    case hinweis = "hinweis"
    case auswahlMehrere = "auswahl-mehrere"
    case auswahlInaktiv = "auswahl-inaktiv"
    case importDialog = "import-dialog"
    case importErsetzen = "import-ersetzen"
    case sicherungGespeichert = "sicherung-gespeichert"
    case unterboard = "unterboard"
    case unsortiertOffen = "unsortiert-offen"
    case karteFixiert = "karte-fixiert"
    case spalteAusgewaehlt = "spalte-ausgewaehlt"
    case kreativ = "kreativ"
    case notizBearbeiten = "notiz-bearbeiten"
    case pfeilAusgewaehlt = "pfeil-ausgewaehlt"
    case pfeilWerkzeug = "pfeil-werkzeug"
    case zeichnen = "zeichnen"
    case strichAusgewaehlt = "strich-ausgewaehlt"
    case medien = "medien"
    case planen = "planen"
    case farbkarte = "farbkarte"
    case aufgabenBearbeiten = "aufgaben-bearbeiten"
    case papierkorb = "papierkorb"
    case einstellungenSicherung = "einstellungen-sicherung"
    case gestalten = "gestalten"
    case hintergrund = "hintergrund"
    case hintergrundBild = "hintergrund-bild"
    case struktur = "struktur"
    case mindmap = "mindmap"
    case rahmenTabelle = "rahmen-tabelle"
    case vorlagen = "vorlagen"
    case schnellNotiz = "schnell-notiz"

    func prepare(_ model: AppModel) {
        let boards = model.boards()
        let main = boards.first { $0.name == SeedData.mainBoardName }
        let media = boards.first { $0.name == SeedData.mediaBoardName }
        model.selectedBoard = main?.uid
        let canvas = model.canvas
        let firstCard = main?.cards.sorted { $0.zIndex < $1.zIndex }.first { $0.text.hasPrefix(SeedData.focusCardPrefix) }
        switch self {
        case .boardKarten:
            break
        case .karteAusgewaehlt:
            canvas?.show(main)
            if let card = firstCard { canvas?.select([card.uid]) }
            focus(canvas)
        case .karteBearbeiten:
            if let card = firstCard { canvas?.beginEditing(card.uid) }
        case .boardZoom25:
            if let canvas { canvas.setViewport(Viewport(centerX: canvas.viewport.centerX, centerY: canvas.viewport.centerY, zoom: 0.25)) }
        case .boardLeer:
            model.selectedBoard = boards.first { $0.name == SeedData.emptyBoardName }?.uid
        case .sidebar:
            model.renamingBoard = boards.first { $0.name == "Küche" }?.uid
        case .loeschenDialog:
            model.askToDelete(main?.uid)
        case .boardBilder:
            model.selectedBoard = media?.uid
        case .bildAusgewaehlt:
            model.selectedBoard = media?.uid
            canvas?.show(media)
            if let card = media?.cards.first(where: { $0.kind == .image && $0.text.hasPrefix("Holzhaus") }) {
                model.canvas?.select([card.uid])
            }
            focus(canvas)
        case .linkDialog:
            model.selectedBoard = media?.uid
            model.linkSheet = LinkSheetRequest(address: "https://www.beispiel-holz.de/terrassendielen")
        case .linkDialogFehler:
            model.selectedBoard = media?.uid
            model.linkSheet = LinkSheetRequest(address: "ftp://alt.example.org", title: "Altes Archiv")
        case .hinweis:
            model.selectedBoard = media?.uid
            model.notice = "Diese Datei ist kein unterstütztes Bild."
        case .auswahlMehrere:
            // S-021: mehrere Karten ausgewählt, die Fläche hat den Fokus (Akzentfarbe)
            canvas?.show(main)
            let some = main?.cards.filter { $0.kind == .text }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.prefix(3) ?? []
            canvas?.select(Set(some.map(\.uid)))
            focus(canvas)
        case .auswahlInaktiv:
            // Hat die Fläche nicht den Fokus, ist die Auswahl grau.
            canvas?.show(main)
            if let card = firstCard { canvas?.select([card.uid]) }
            canvas?.window?.makeFirstResponder(nil)
        case .importDialog:
            openSampleBackup(model, mode: .add)
        case .importErsetzen:
            openSampleBackup(model, mode: .replace)
        case .sicherungGespeichert:
            model.showNotice("Sicherung gespeichert", reveal: URL(fileURLWithPath: "/tmp"))
        case .unterboard:
            // S-032: zwei Ebenen tief, Pfadleiste und aufgeklappter Baum in der Seitenleiste.
            model.selectedBoard = boards.first { $0.name == SeedData.deepBoardName }?.uid
        case .unsortiertOffen:
            model.inboxOpen = true
        case .karteFixiert:
            canvas?.show(main)
            if let card = main?.cards.first(where: { $0.text.hasPrefix(SeedData.lockedCardPrefix) }) { canvas?.select([card.uid]) }
            focus(canvas)
        case .spalteAusgewaehlt:
            canvas?.show(main)
            if let card = main?.cards.first(where: { $0.kind == .column }) { canvas?.select([card.uid]) }
            focus(canvas)
        case .kreativ, .notizBearbeiten, .pfeilAusgewaehlt, .pfeilWerkzeug, .zeichnen, .strichAusgewaehlt:
            // S-039 bis S-043: Notizzettel, farbige Spalte, Pfeile, farbige Boards in der Seitenleiste.
            let creative = boards.first { $0.name == SeedData.creativeBoardName }
            model.selectedBoard = creative?.uid
            canvas?.show(creative)
            let live = creative?.cards.filter { !$0.isDeleted } ?? []
            switch self {
            case .notizBearbeiten:
                if let note = live.first(where: { $0.text.hasPrefix("Anna") }) { canvas?.beginEditing(note.uid) }
            case .pfeilAusgewaehlt:
                if let arrow = live.first(where: { $0.kind == .arrow && $0.color == CardColor.sky.rawValue }) { canvas?.select([arrow.uid]) }
                focus(canvas)
            case .pfeilWerkzeug:
                canvas?.setArrowMode(true)
            case .zeichnen:
                // S-044: Stiftleiste mit dem Marker in Koralle.
                model.setPenColor(.coral, for: .marker)
                canvas?.chooseDrawTool(.marker)
            case .strichAusgewaehlt:
                if let stroke = live.first(where: { $0.kind == .stroke && $0.pen == Pen.marker.rawValue && $0.color == CardColor.coral.rawValue }) {
                    canvas?.select([stroke.uid])
                }
                focus(canvas)
            default:
                break
            }
        case .planen, .farbkarte, .aufgabenBearbeiten:
            // S-050 bis S-053: Aufgabenlisten, Farbkarten, Informationsbereich rechts.
            let planning = boards.first { $0.name == SeedData.planningBoardName }
            model.selectedBoard = planning?.uid
            canvas?.show(planning)
            let live = planning?.cards.filter { !$0.isDeleted } ?? []
            let target = self == .farbkarte
                ? live.first { $0.kind == .swatch && $0.text == SeedData.swatchName }
                : live.filter { $0.kind == .tasks }.min { $0.x < $1.x }
            if let target { canvas?.select([target.uid]) }
            model.inspectorOpen = self != .aufgabenBearbeiten
            // Neben der Werkzeugleiste: links die Listen, bei der Farbkarte die Palette.
            canvas?.setViewport(self != .farbkarte ? Viewport(centerX: 250, centerY: 250, zoom: 0.9) : Viewport(centerX: 790, centerY: 280, zoom: 1))
            focus(canvas)
            if self == .aufgabenBearbeiten, let target { canvas?.beginEditing(target.uid) }
        case .gestalten, .hintergrund:
            // S-058 bis S-061: Karo auf Blau, Formen, Sticker, Schriften; Informationsbereich offen.
            let design = boards.first { $0.name == SeedData.designBoardName }
            model.selectedBoard = design?.uid
            canvas?.show(design)
            model.inspectorOpen = true
            canvas?.setViewport(Viewport(centerX: 330, centerY: 200, zoom: 0.62))
            if self == .gestalten, let bubble = design?.cards.first(where: { $0.kind == .shape && $0.shape == ShapeKind.bubble.rawValue }) {
                canvas?.select([bubble.uid])
            }
            focus(canvas)
        case .struktur, .mindmap, .rahmenTabelle:
            // S-065 bis S-068: Rahmen, Tabelle, Zeitstrahl, Kanban; S-064: Mindmap im Mindmap-Modus.
            let title = switch self {
            case .struktur: BoardTemplate.project.title
            case .mindmap: BoardTemplate.mindmap.title
            default: BoardTemplate.travel.title
            }
            let target = boards.first { $0.name == title }
            model.selectedBoard = target?.uid
            canvas?.show(target)
            if let target {
                canvas?.setViewport(Viewport(centerX: target.viewportX, centerY: target.viewportY, zoom: target.zoom))
            }
            if self == .mindmap { canvas?.setMindmapMode(true) }
            focus(canvas)
        case .vorlagen:
            // S-069, S-070: Dialog „Neues Board aus Vorlage“.
            model.templatesOpen = true
        case .schnellNotiz:
            // S-071: das kleine Fenster über allem.
            QuickNote.shared.model = model
            QuickNote.shared.show()
        case .hintergrundBild:
            // S-058: Hintergrundbild, fest am Fenster.
            model.selectedBoard = boards.first { $0.name == SeedData.readingBoardName }?.uid
        case .papierkorb:
            // S-055: Sheet mit einem Board und zwei Karten-Einträgen aus den Beispieldaten.
            model.trashOpen = true
        case .einstellungenSicherung:
            // S-056, S-057: Einstellungen mit drei Sicherungen im Testordner.
            writeSampleAutoBackups(model)
            model.openSettingsWindow?()
        case .medien:
            // S-047 bis S-049: Linkvorschau, Audiokarte (spielt, 40 %) und Spotify-Karte.
            // Der Zustand „spielt“ ist nur vorgegeben, es erklingt nichts.
            let creative = boards.first { $0.name == SeedData.creativeBoardName }
            model.selectedBoard = creative?.uid
            canvas?.show(creative)
            canvas?.setViewport(Viewport(centerX: 330, centerY: 560, zoom: 1))
            if let audio = creative?.cards.first(where: { $0.kind == .audio }) {
                model.player.inject(.init(card: audio.uid, playing: true, position: 74.8, duration: 187))
                canvas?.select([audio.uid])
            }
            focus(canvas)
        }
    }

    /// Drei Sicherungen im Testordner: heute (echt) und zwei Kopien mit älterem Namen und Datum.
    private func writeSampleAutoBackups(_ model: AppModel) {
        let folder = Store.defaultAutoBackupFolder
        guard Store.isOverridden, let manifest = try? Backup.manifest(from: model.container.mainContext) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let now = Date.now
        guard case .written(let today) = AutoBackup.run(manifest, images: model.images, audio: model.audio, folder: folder,
                                                       force: true, now: now, discard: { _ in }) else { return }
        for days in [1, 2] {
            let date = now.addingTimeInterval(-Double(days) * 86_400)
            let copy = folder.appending(path: AutoBackup.fileName(for: date))
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: today, to: copy)
            try? FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(-3 * 3600)], ofItemAtPath: copy.path)
        }
        model.autoBackupSettingsVersion += 1
    }

    /// Das Einstellungsfenster, wenn es offen ist.
    static var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && ($0.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true || $0.title == "Sicherung") }
    }

    /// Eine echte Sicherung der Beispieldaten, geöffnet wie beim Import.
    private func openSampleBackup(_ model: AppModel, mode: Backup.Mode) {
        let file = URL(fileURLWithPath: "/tmp/Pinnwerk-Snapshot-\(UUID().uuidString)/Pinnwerk-Sicherung 2026-11-29.pinnwerk-backup")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let manifest = try? Backup.manifest(from: model.container.mainContext),
              (try? Backup.write(manifest, images: model.images, to: file)) != nil,
              let opened = try? Backup.open(file) else { return }
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        model.importPhase = .choosing
        model.importRequest = ImportRequest(opened: opened, name: "Pinnwerk-Sicherung 2026-11-29",
                                            currentBoards: model.topBoards().count, startMode: mode)
    }

    private func focus(_ canvas: BoardCanvasView?) {
        guard let canvas else { return }
        canvas.window?.makeFirstResponder(canvas)
    }

    /// Zustand zurücksetzen, ohne etwas zu speichern, das der Nutzer nicht getan hat.
    func reset(_ model: AppModel) {
        model.canvas?.endEditing()
        model.canvas?.select([])
        model.renamingBoard = nil
        model.boardToDelete = nil
        model.linkSheet = nil
        model.notice = nil
        model.noticeReveal = nil
        model.importRequest?.opened.discard()
        model.importRequest = nil
        model.importPhase = nil
        model.inboxOpen = false
        model.inspectorOpen = false
        model.trashOpen = false
        model.templatesOpen = false
        QuickNote.shared.close()
        if model.mindmapMode { model.canvas?.setMindmapMode(false) }
        SnapshotPage.settingsWindow?.close()
        model.player.inject(nil)
        if model.arrowMode { model.canvas?.setArrowMode(false) }
        if model.drawMode { model.canvas?.setDrawMode(false) }
        if self == .boardZoom25, let canvas = model.canvas, let board = canvas.board {
            canvas.setViewport(Viewport(centerX: SeedData.mainCenter.x, centerY: SeedData.mainCenter.y, zoom: 1))
            _ = board
        }
    }
}
