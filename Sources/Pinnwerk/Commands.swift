import SwiftUI
import PinnwerkKit

/// Die Menüleiste (UX 4). Ablage, Karte, Darstellung. „Einsetzen“ im Menü Bearbeiten geht
/// über die Fläche (paste:), ebenso Ausschneiden, Kopieren, Duplizieren und Widerrufen.
/// Kein Menükürzel auf ⌫, ⌘⌫, ↩ oder Pfeilen: Die würden auch in Textfeldern auslösen.
/// Diese Tasten verarbeiten Fläche und Seitenleiste selbst.
struct PinnwerkCommands: Commands {
    let model: AppModel
    let hasBoard: Bool
    let selectedLink: Bool
    let hasSelection: Bool

    var body: some Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {
            Button("Neues Board") { model.addBoard() }
                .keyboardShortcut("n")
            Button("Board umbenennen") { model.renamingBoard = model.selectedBoard }
                .disabled(!hasBoard)
            Button("Board löschen …") { model.askToDelete(model.selectedBoard) }
                .disabled(!hasBoard)
            Divider()
            Button("Sicherung exportieren …") { model.chooseBackupDestination() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Sicherung importieren …") { model.chooseBackupToImport() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        // Bearbeiten: Widerrufen, Wiederholen, Ausschneiden, Kopieren, Einsetzen, Löschen und
        // Alles auswählen liefert das System; sie gehen über die Fläche (undo:, cut:, copy: …).
        // Duplizieren geht denselben Weg, damit es in Textfeldern nichts auslöst.
        CommandGroup(after: .pasteboard) {
            Button("Duplizieren") { NSApp.sendAction(#selector(BoardCanvasView.duplicate(_:)), to: nil, from: nil) }
                .keyboardShortcut("d")
                .disabled(!hasSelection)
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
            Button("Vollbild") { NSApp.keyWindow?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [.command, .control])
            Divider()
        }
    }
}
