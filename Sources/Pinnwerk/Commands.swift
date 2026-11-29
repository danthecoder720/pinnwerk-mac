import SwiftUI
import PinnwerkKit

/// Die Menüleiste (UX 4). Ablage, Karte, Darstellung. „Einsetzen“ im Menü Bearbeiten geht
/// über die Fläche (paste:). Ausschneiden, Kopieren, Duplizieren, Widerrufen folgen in Phase 7.
/// Kein Menükürzel auf ⌫, ⌘⌫, ↩ oder Pfeilen: Die würden auch in Textfeldern auslösen.
/// Diese Tasten verarbeiten Fläche und Seitenleiste selbst.
struct PinnwerkCommands: Commands {
    let model: AppModel
    let hasBoard: Bool
    let selectedLink: Bool

    var body: some Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {
            Button("Neues Board") { model.addBoard() }
                .keyboardShortcut("n")
            Button("Board umbenennen") { model.renamingBoard = model.selectedBoard }
                .disabled(!hasBoard)
            Button("Board löschen …") { model.askToDelete(model.selectedBoard) }
                .disabled(!hasBoard)
        }
        CommandMenu("Karte") {
            Button("Neue Textkarte") { model.canvas?.createTextCardInCenter() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neuer Link …") { model.askForNewLink() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Bild hinzufügen …") { model.canvas?.chooseImages() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Divider()
            Button("Bearbeiten") {
                if let canvas = model.canvas, canvas.selection.count == 1, let id = canvas.selection.first {
                    canvas.beginEditing(id)
                }
            }
            .disabled(!hasBoard)
            Button("Im Browser öffnen") {
                if let canvas = model.canvas, let id = canvas.selectedLink { canvas.openLink(id) }
            }
            .keyboardShortcut("o")
            .disabled(!selectedLink)
        }
        CommandGroup(before: .sidebar) {
            Button("Vergrößern") { model.canvas?.zoomStep(up: true) }
                .keyboardShortcut("+")
                .disabled(!hasBoard)
            Button("Verkleinern") { model.canvas?.zoomStep(up: false) }
                .keyboardShortcut("-")
                .disabled(!hasBoard)
            Button("Originalgröße") { model.canvas?.zoomToActualSize() }
                .keyboardShortcut("0")
                .disabled(!hasBoard)
            Button("Alles zeigen") { model.canvas?.zoomToFit() }
                .keyboardShortcut("9")
                .disabled(!hasBoard)
            Divider()
        }
    }
}
