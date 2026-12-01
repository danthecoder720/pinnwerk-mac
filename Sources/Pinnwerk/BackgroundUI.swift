import AppKit
import SwiftUI
import PinnwerkKit

// Hintergrund eines Boards (S-058): Muster, Farbe, Bild. Einstellen im Informationsbereich,
// wenn keine Karte ausgewählt ist, und im Menü Darstellung ▸ Hintergrund.
// Jede Änderung lässt sich mit ⌘Z widerrufen.

extension AppModel {
    var currentBoard: Board? { board(selectedBoard) }

    /// Ändert den Hintergrund und legt einen Widerrufen-Schritt an.
    func setBackground(of board: Board, pattern: BoardPattern? = nil, color: CardColor?? = nil, image: String? = nil) {
        let old = (board.background, board.backgroundColor, board.backgroundImage)
        let new = (pattern?.rawValue ?? old.0, color.map { $0?.rawValue ?? "" } ?? old.1, image ?? old.2)
        guard new != old else { return }
        apply(board, new)
        guard let undo = canvas?.undoManager else { return }
        // Wie bei den Karten (registerStep): ohne offene Gruppe eine eigene, geschlossene,
        // sonst landen spätere Schritte ohne Ereignis mit in diesem.
        let own = undo.groupingLevel == 0 && undo.groupsByEvent && !undo.isUndoing && !undo.isRedoing
        if own {
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
        }
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.setBackground(of: board, pattern: .named(old.0), color: .some(CardColor.named(old.1)), image: old.2)
            }
        }
        undo.setActionName("Hintergrund ändern")
        if own {
            undo.endUndoGrouping()
            undo.groupsByEvent = true
        }
    }

    private func apply(_ board: Board, _ values: (String, String, String)) {
        board.background = values.0
        board.backgroundColor = values.1
        board.backgroundImage = values.2
        scheduleSave()
        backgroundVersion += 1
        if canvas?.board?.uid == board.uid { canvas?.applyBackground() }
    }

    /// Bild wählen: wird in den Bilder-Ordner kopiert, das Original bleibt, wo es ist.
    func chooseBackgroundImage() {
        guard let board = currentBoard else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.prompt = "Als Hintergrund"
        panel.message = "Wähle ein Bild für den Hintergrund von „\(board.name)“."
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                do {
                    let item = try self.images.importFile(at: url)
                    self.setBackground(of: board, image: item.fileName)
                } catch {
                    self.showNotice("„\(url.lastPathComponent)“ ist kein Bild, das Pinnwerk lesen kann.")
                }
            }
        }
    }
}

/// Im Informationsbereich, wenn keine Karte ausgewählt ist.
struct BackgroundSection: View {
    @Environment(AppModel.self) private var model
    let board: Board

    var body: some View {
        let _ = model.backgroundVersion
        let pattern = BoardPattern.named(board.background)
        let color = CardColor.named(board.backgroundColor)
        Section("Hintergrund") {
            Picker("Muster", selection: Binding(get: { pattern }, set: { model.setBackground(of: board, pattern: $0) })) {
                ForEach(BoardPattern.allCases, id: \.self) { p in
                    Label(p.title, systemImage: p.symbol).tag(p)
                }
            }
            LabeledContent("Farbe") {
                HStack(spacing: 0) {
                    ForEach([CardColor?.none] + CardColor.allCases.map(Optional.some), id: \.self) { c in
                        Button {
                            model.setBackground(of: board, color: .some(c))
                        } label: {
                            Circle()
                                .fill(c.map { Color(nsColor: CardPalette.ink($0)) } ?? Color(nsColor: CardPalette.board))
                                .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor)))
                                .frame(width: 12, height: 12)
                                .padding(Space.xs)
                                .overlay(Circle().strokeBorder(color == c ? Color.accentColor : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .help(c.map { "Hintergrund \($0.title)" } ?? "Standardhintergrund")
                        .accessibilityLabel(c.map { "Hintergrund \($0.title)" } ?? "Standardhintergrund")
                        .accessibilityAddTraits(color == c ? .isSelected : [])
                    }
                }
            }
            LabeledContent("Bild") {
                HStack(spacing: Space.sm) {
                    Button(board.backgroundImage.isEmpty ? "Wählen …" : "Ändern …") { model.chooseBackgroundImage() }
                    if !board.backgroundImage.isEmpty {
                        Button("Entfernen") { model.setBackground(of: board, image: "") }
                    }
                }
            }
        }
    }
}

/// Menü Darstellung ▸ Hintergrund.
struct BackgroundMenu: View {
    let model: AppModel

    var body: some View {
        Menu("Hintergrund") {
            ForEach(BoardPattern.allCases, id: \.self) { p in
                Button(p.title) { if let b = model.currentBoard { model.setBackground(of: b, pattern: p) } }
            }
            Divider()
            Menu("Farbe") {
                Button("Standard") { if let b = model.currentBoard { model.setBackground(of: b, color: .some(nil)) } }
                ForEach(CardColor.allCases, id: \.self) { c in
                    Button(c.title) { if let b = model.currentBoard { model.setBackground(of: b, color: .some(c)) } }
                }
            }
            Divider()
            Button("Bild wählen …") { model.chooseBackgroundImage() }
            Button("Bild entfernen") { if let b = model.currentBoard { model.setBackground(of: b, image: "") } }
        }
    }
}
