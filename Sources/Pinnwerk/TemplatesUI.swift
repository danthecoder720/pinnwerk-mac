import AppKit
import SwiftUI
import PinnwerkKit

// Vorlagen (S-069, S-070): „Neues Board aus Vorlage …“ zeigt die eingebauten Vorlagen und
// die eigenen aus dem Ordner „Vorlagen“; „Board als Vorlage sichern …“ legt eine Datei dort ab.

extension Store {
    /// Eigene Vorlagen liegen neben der Datenbank in „Vorlagen“, bei einer Testdatenbank in `<datei>-Vorlagen`.
    static var templatesURL: URL {
        if isOverridden { return URL(fileURLWithPath: url.path + "-Vorlagen", isDirectory: true) }
        return url.deletingLastPathComponent().appending(path: "Vorlagen", directoryHint: .isDirectory)
    }
}

/// Eine Vorlage im Auswahlfenster: eingebaut oder eigene Datei.
enum TemplateChoice: Hashable, Identifiable {
    case builtIn(BoardTemplate)
    case file(URL)

    var id: String {
        switch self {
        case .builtIn(let t): "builtin-" + t.rawValue
        case .file(let url): url.path
        }
    }

    var title: String {
        switch self {
        case .builtIn(let t): t.title
        case .file(let url): TemplateFile.displayName(url)
        }
    }
}

extension AppModel {
    /// Neues Board aus einer eingebauten Vorlage, unten in der Seitenleiste, gleich geöffnet.
    @discardableResult
    func createBoard(from template: BoardTemplate) -> Board {
        canvas?.endEditing()
        let board = template.insert(into: container.mainContext, sortIndex: (topBoards().map(\.sortIndex).max() ?? -1) + 1)
        saveNow()
        selectedBoard = board.uid
        showNotice("Board „\(board.name)“ aus der Vorlage angelegt")
        return board
    }

    /// Neues Board aus einer eigenen Vorlage: wie „Sicherung importieren“ mit „Hinzufügen“, nur ohne Rückfrage.
    @discardableResult
    func createBoard(fromFile url: URL) async -> Board? {
        canvas?.endEditing()
        flushSave()
        let images = self.images, audio = self.audio
        let prepared = await withBusy("Vorlage wird geöffnet …") {
            await Task.detached(priority: .userInitiated) { () -> (Backup.Opened, [String: String], [String: String])? in
                guard let opened = try? Backup.open(url) else { return nil }
                let imageMap = (try? Backup.copyImages(of: opened, into: images)) ?? [:]
                let audioMap = (try? Backup.copyAudio(of: opened, into: audio)) ?? [:]
                return (opened, imageMap, audioMap)
            }.value
        }
        guard let (opened, imageMap, audioMap) = prepared else {
            showNotice("Diese Vorlage ließ sich nicht öffnen. Es wurde nichts verändert.")
            return nil
        }
        defer { opened.discard() }
        guard let result = try? Backup.apply(opened.manifest, imageMapping: imageMap, audioMapping: audioMap, mode: .add, in: container.mainContext),
              let id = result.boardIDs.first, let board = board(id) else {
            Backup.removeCopies(imageMap, from: images)
            showNotice("Die Vorlage ließ sich nicht anlegen. Es wurde nichts verändert.")
            return nil
        }
        board.createdAt = .now
        saveNow()
        selectedBoard = board.uid
        showNotice("Board „\(board.name)“ aus der Vorlage angelegt")
        return board
    }

    /// Das gezeigte Board als Vorlage sichern. Gibt es den Namen schon, bekommt die neue eine Zahl.
    @discardableResult
    func saveBoardAsTemplate(_ board: Board? = nil, name: String? = nil) async -> URL? {
        guard let board = board ?? currentBoard else { return nil }
        canvas?.endEditing()
        flushSave()
        let folder = Store.templatesURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = name ?? board.name
        var target = folder.appending(path: TemplateFile.fileName(for: base))
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appending(path: TemplateFile.fileName(for: "\(base) \(n)"))
            n += 1
        }
        let manifest = TemplateFile.manifest(for: board, in: container.mainContext)
        let images = self.images, audio = self.audio, destination = target
        let ok = await withBusy("Vorlage wird gesichert …") {
            await Task.detached(priority: .userInitiated) {
                (try? Backup.write(manifest, images: images, audio: audio, to: destination)) != nil
            }.value
        }
        templatesVersion += 1
        if ok {
            showNotice("Vorlage „\(TemplateFile.displayName(target))“ gesichert", reveal: target)
            return target
        }
        showNotice("Die Vorlage ließ sich nicht sichern. Ist genug Platz frei?")
        return nil
    }

    /// Eine eigene Vorlage in den Papierkorb des Macs legen (Testläufe löschen direkt).
    func removeTemplate(_ url: URL) {
        if Store.isOverridden { try? FileManager.default.removeItem(at: url) }
        else { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        templatesVersion += 1
    }
}

struct TemplateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: TemplateChoice = .builtIn(.travel)
    @State private var toRemove: URL?

    var body: some View {
        let own = model.templatesVersion >= 0 ? TemplateFile.list(in: Store.templatesURL) : []
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Neues Board aus Vorlage")
                .font(.headline)
            List(selection: Binding(get: { choice }, set: { if let c = $0 { choice = c } })) {
                Section("Mitgeliefert") {
                    ForEach(BoardTemplate.allCases) { template in
                        TemplateRow(title: template.title, summary: template.summary, symbol: template.symbol)
                            .tag(TemplateChoice.builtIn(template))
                    }
                }
                Section("Eigene Vorlagen") {
                    if own.isEmpty {
                        Text("Sichere ein Board mit „Board als Vorlage sichern …“, dann erscheint es hier.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(own, id: \.self) { url in
                        TemplateRow(title: TemplateFile.displayName(url), summary: "Eigene Vorlage", symbol: "square.on.square")
                            .tag(TemplateChoice.file(url))
                            .contextMenu {
                                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Button("In den Papierkorb legen …") { toRemove = url }
                            }
                    }
                }
            }
            .listStyle(.bordered)
            .frame(height: 400)
            HStack {
                Button("Vorlagen-Ordner zeigen") {
                    try? FileManager.default.createDirectory(at: Store.templatesURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([Store.templatesURL])
                }
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Erstellen") { create() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .noInitialFocus()
        .confirmationDialog("Vorlage in den Papierkorb legen?", isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }),
                            presenting: toRemove) { url in
            Button("In den Papierkorb", role: .destructive) {
                model.removeTemplate(url)
                if choice == .file(url) { choice = .builtIn(.travel) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { url in
            Text("„\(TemplateFile.displayName(url))“ kommt in den Papierkorb des Macs. Boards, die aus ihr entstanden sind, bleiben.")
        }
    }

    private func create() {
        let picked = choice
        dismiss()
        switch picked {
        case .builtIn(let template): model.createBoard(from: template)
        case .file(let url): Task { _ = await model.createBoard(fromFile: url) }
        }
    }
}

private struct TemplateRow: View {
    let title: String
    let summary: String
    let symbol: String

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Space.xs)
    }
}
