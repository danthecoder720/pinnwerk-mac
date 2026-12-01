import SwiftData
import SwiftUI
import PinnwerkKit

// Papierkorb (S-054, S-055): Gelöschte Karten und Boards 30 Tage lang zurückholen.
// Die Logik steckt in PinnwerkKit/Trash.swift, hier nur App-Zustand und Ansicht.

extension AppModel {
    func trashItems() -> [TrashItem] { Trash.items(in: container.mainContext) }

    /// Für das Symbol in der Seitenleiste: zählt, ohne die Einträge zu lesen.
    func trashCount() -> Int {
        _ = trashVersion
        return (try? container.mainContext.fetchCount(FetchDescriptor<TrashItem>())) ?? 0
    }

    /// Beim Start: abgelaufene und bereits zurückgeholte Einträge entfernen.
    func purgeTrash(now: Date = .now) {
        if Trash.purge(now: now, in: container.mainContext) > 0 { saveNow() }
    }

    /// Eintrag zurücklegen und sein Board öffnen. Die Liste zum Widerrufen wird geleert,
    /// damit ⌘Z danach nichts zurückdreht, was der Papierkorb schon wiederhergestellt hat.
    @discardableResult
    func restoreFromTrash(_ item: TrashItem) -> Trash.Restored? {
        canvas?.endEditing()
        let name = item.title
        let isBoard = Trash.kind(of: item) == .board
        guard let result = Trash.restore(item, in: container.mainContext) else {
            showNotice("Dieser Eintrag lässt sich nicht wiederherstellen.")
            return nil
        }
        saveNow()
        trashVersion += 1
        canvas?.undoManager?.removeAllActions()
        canvas?.reloadCards()
        if let id = result.boardUID {
            if selectedBoard == id { canvas?.reloadCards() } else { selectedBoard = id }
        }
        if isBoard {
            showNotice("„\(name)“ ist wieder da.")
        } else if result.newBoard {
            showNotice("Das ursprüngliche Board gibt es nicht mehr. Die Karten liegen im neuen Board „\(board(result.boardUID)?.name ?? "")“.")
        } else {
            showNotice(result.cards == 1 ? "1 Karte ist wieder da." : "\(result.cards) Karten sind wieder da.")
        }
        return result
    }

    func deleteFromTrash(_ item: TrashItem) {
        Trash.delete(item, in: container.mainContext)
        saveNow()
        trashVersion += 1
    }

    func emptyTrash() {
        Trash.empty(in: container.mainContext)
        saveNow()
        trashVersion += 1
    }
}

/// Sheet „Papierkorb“: Liste der Einträge, Zurücklegen, endgültig löschen, leeren.
struct TrashSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEmpty = false
    @State private var toDelete: TrashItem?

    var body: some View {
        // trashVersion lesen, damit die Liste nach jeder Änderung neu gebaut wird.
        let items = model.trashVersion >= 0 ? model.trashItems() : []
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Papierkorb")
                    .font(.headline)
                Text("Gelöschte Karten und Boards bleiben \(Trash.keepDays) Tage hier, dann werden sie endgültig entfernt.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if items.isEmpty {
                ContentUnavailableView("Der Papierkorb ist leer", systemImage: "trash",
                                       description: Text("Was du löschst, landet zuerst hier."))
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                List(items) { item in
                    TrashRow(item: item, restore: { restore(item) }, delete: { toDelete = item })
                }
                .listStyle(.bordered)
                .alternatingRowBackgrounds()
                // So hoch wie die Einträge, ab acht Einträgen scrollt die Liste.
                .frame(height: CGFloat(min(items.count, 8)) * 46 + 8)
            }
            HStack {
                Button("Papierkorb leeren …", role: .destructive) { confirmEmpty = true }
                    .disabled(items.isEmpty)
                Spacer()
                Button("Fertig") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 600)
        .noInitialFocus()
        .confirmationDialog("Papierkorb leeren?", isPresented: $confirmEmpty) {
            Button("Leeren", role: .destructive) { model.emptyTrash() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(items.count == 1 ? "Der Eintrag wird endgültig gelöscht. Das kann nicht widerrufen werden."
                 : "Alle \(items.count) Einträge werden endgültig gelöscht. Das kann nicht widerrufen werden.")
        }
        .confirmationDialog("Endgültig löschen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            presenting: toDelete) { item in
            Button("Löschen", role: .destructive) { model.deleteFromTrash(item) }
            Button("Abbrechen", role: .cancel) {}
        } message: { item in
            Text("„\(item.title)“ wird endgültig gelöscht. Das kann nicht widerrufen werden.")
        }
    }

    private func restore(_ item: TrashItem) {
        if model.restoreFromTrash(item) != nil { dismiss() }
    }
}

private struct TrashRow: View {
    let item: TrashItem
    let restore: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: Trash.kind(of: item) == .board ? "square.on.square" : "doc.text")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? "Ohne Titel" : item.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(item.title)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            Button("Zurücklegen", action: restore)
                .help("Wieder an seinen Platz legen")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Zurücklegen", action: restore)
            Divider()
            Button("Endgültig löschen …", role: .destructive, action: delete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Zurücklegen", restore)
        .accessibilityAction(named: "Endgültig löschen", delete)
    }

    private var detail: String {
        let count = item.cardCount == 1 ? "1 Karte" : "\(item.cardCount) Karten"
        let what: String
        if Trash.kind(of: item) == .board {
            what = "Board mit \(count)"
        } else {
            what = item.originName.isEmpty ? count : "\(count) aus „\(item.originName)“"
        }
        let age = Date.now.timeIntervalSince(item.deletedAt)
        let days = Int(age / 86_400)
        let deleted = days < 1 ? item.deletedAt.formatted(.relative(presentation: .numeric, unitsStyle: .wide))
            : days == 1 ? "vor 1 Tag" : "vor \(days) Tagen"
        // Aufgerundet: Nach einer Stunde bleiben noch 30 Tage.
        let left = max(1, Int((Trash.expiry(of: item).timeIntervalSinceNow / 86_400).rounded(.up)))
        let remain = left == 1 ? "noch 1 Tag" : "noch \(left) Tage"
        return "\(what) · \(deleted) gelöscht · \(remain)"
    }
}
