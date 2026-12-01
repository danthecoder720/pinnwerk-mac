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
    let selectionLocked: Bool
    let canGoUp: Bool
    let arrowMode: Bool
    let drawMode: Bool
    let inspectorOpen: Bool
    let mindmapMode: Bool

    var body: some Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {
            Button("Neues Board") { model.addBoard() }
                .keyboardShortcut("n")
            Button("Neues Board aus Vorlage …") { model.templatesOpen = true }
                .keyboardShortcut("n", modifiers: [.command, .option, .shift])
            Button("Board als Vorlage sichern …") { Task { await model.saveBoardAsTemplate() } }
                .disabled(!hasBoard)
            Button("Schnell-Notiz") { QuickNote.shared.show() }
                .keyboardShortcut("n", modifiers: [.control, .option])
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
            Button("Jetzt sichern") { model.runAutoBackup(force: true) }
            Divider()
            Button("Papierkorb …") { model.trashOpen = true }
        }
        // Bearbeiten: Widerrufen, Wiederholen, Ausschneiden, Kopieren, Einsetzen, Löschen und
        // Alles auswählen liefert das System; sie gehen über die Fläche (undo:, cut:, copy: …).
        // Duplizieren geht denselben Weg, damit es in Textfeldern nichts auslöst.
        CommandGroup(after: .pasteboard) {
            Button("Duplizieren") { NSApp.sendAction(#selector(BoardCanvasView.duplicate(_:)), to: nil, from: nil) }
                .keyboardShortcut("d")
            Button("Als Text einsetzen") { NSApp.sendAction(#selector(BoardCanvasView.pasteAsText(_:)), to: nil, from: nil) }
                .keyboardShortcut("v", modifiers: [.command, .option, .shift])
                .disabled(!hasSelection)
        }
        CommandMenu("Karte") {
            Button("Neue Textkarte") { model.canvas?.createTextCardInCenter() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neuer Notizzettel") { model.canvas?.use(.note) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neues Unterboard") { model.canvas?.use(.board) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!hasBoard)
            Button("Neue Spalte") { model.canvas?.use(.column) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neuer Link …") { model.askForNewLink() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neue Aufgabenliste") { model.canvas?.use(.tasks) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Neue Farbkarte") { model.canvas?.use(.swatch) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Menu("Neue Form") {
                ForEach(ShapeKind.allCases, id: \.self) { shape in
                    Button(shape.title) { _ = model.canvas?.createShape(shape) }
                }
            }
            .disabled(!hasBoard)
            Button("Neuer Sticker") { model.canvas?.use(.sticker) }
                .disabled(!hasBoard)
            Button("Neuer Rahmen") { model.canvas?.createFrame() }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(!hasBoard)
            Button("Neue Tabelle") { model.canvas?.createStructured(.table) }
                .disabled(!hasBoard)
            Button("Neuer Zeitstrahl") { model.canvas?.createStructured(.timeline) }
                .disabled(!hasBoard)
            Button("Neues Kanban") { model.canvas?.createStructured(.kanban) }
                .disabled(!hasBoard)
            Button("Neue Mindmap") { model.canvas?.createMindmap() }
                .disabled(!hasBoard)
            Button("Bild hinzufügen …") { model.canvas?.chooseImages() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Audio hinzufügen …") { model.canvas?.chooseAudio() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button("Abspielen oder anhalten") { model.canvas?.toggleSelectedMedia() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!hasSelection)
            Divider()
            Toggle("Pfeile ziehen", isOn: Binding(get: { arrowMode }, set: { model.canvas?.setArrowMode($0) }))
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Toggle("Zeichnen", isOn: Binding(get: { drawMode }, set: { model.canvas?.setDrawMode($0) }))
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Menu("Stift") {
                ForEach(DrawTool.allCases) { tool in
                    Button(tool.title) { model.canvas?.chooseDrawTool(tool) }
                }
            }
            .disabled(!hasBoard)
            Button("Mit Pfeil verbinden") { model.canvas?.connectSelection() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(!hasSelection)
            Toggle("Mindmap-Modus", isOn: Binding(get: { mindmapMode }, set: { model.canvas?.setMindmapMode($0) }))
                .keyboardShortcut("m", modifiers: [.command, .option])
                .disabled(!hasBoard)
            Menu("Farbe") {
                Button("Ohne Farbe") { model.canvas?.setColor(nil) }
                ForEach(CardColor.allCases, id: \.self) { color in
                    Button(color.title) { model.canvas?.setColor(color) }
                }
            }
            .disabled(!hasSelection)
            Menu("Schrift") {
                ForEach(CardFont.allCases, id: \.self) { font in
                    Button(font.title) { model.canvas?.setFont(font) }
                }
            }
            .disabled(!hasSelection)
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
            Divider()
            // Kürzel ⌥⌘↑/↓ verarbeitet die Fläche selbst (Pfeile nie als Menükürzel, siehe oben).
            Menu("Anordnen") {
                Button("Nach vorne holen") { model.canvas?.arrange(.forward) }
                Button("Nach hinten legen") { model.canvas?.arrange(.backward) }
                Button("Ganz nach vorne") { model.canvas?.arrange(.front) }
                Button("Ganz nach hinten") { model.canvas?.arrange(.back) }
            }
            .disabled(!hasSelection)
            Menu("Ausrichten") {
                ForEach(Arrange.Mode.allCases, id: \.self) { mode in
                    Button(mode.title) { model.canvas?.arrangeSelection(mode) }
                }
            }
            .disabled(!hasSelection)
            Button(selectionLocked ? "Fixierung lösen" : "Position fixieren") { model.canvas?.toggleLock() }
                .disabled(!hasSelection)
            Button("In „Unsortiert“ legen") { model.canvas?.moveSelectionToInbox() }
                .disabled(!hasSelection)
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
            BackgroundMenu(model: model)
                .disabled(!hasBoard)
            Divider()
            Button("Übergeordnetes Board") { model.openParent() }
                .disabled(!canGoUp)
            Button("Fach „Unsortiert“") { model.inboxOpen.toggle() }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!hasBoard)
            Button(inspectorOpen ? "Informationen ausblenden" : "Informationen einblenden") { model.inspectorOpen.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!hasBoard)
            Divider()
            Button("Vollbild") { NSApp.keyWindow?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [.command, .control])
            Divider()
        }
    }
}
