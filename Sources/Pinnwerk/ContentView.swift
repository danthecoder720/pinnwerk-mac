import SwiftData
import SwiftUI
import PinnwerkKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Query(sort: \Board.sortIndex) private var boards: [Board]

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar(boards: boards)
        } detail: {
            detail
                .overlay(alignment: .bottom) { NoticeView().padding(.bottom, model.drawMode ? 56 : 0) }
        }
        .alert(deleteTitle, isPresented: deleteBinding, presenting: model.board(model.boardToDelete)) { board in
            Button("In den Papierkorb", role: .destructive) { model.deleteBoard(board) }
            Button("Abbrechen", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: { board in
            Text(deleteMessage(board))
        }
        .sheet(item: $model.linkSheet) { request in
            LinkSheet(request: request)
        }
        .sheet(isPresented: $model.trashOpen) {
            TrashSheet()
        }
        .sheet(isPresented: $model.templatesOpen) {
            TemplateSheet()
        }
        .sheet(item: $model.importRequest) { request in
            ImportSheet(request: request)
                .interactiveDismissDisabled()
        }
        .task {
            model.openSettingsWindow = { openSettings() }
            SeedData.insertIfRequested(into: model)
            model.purgeTrash()
            model.moveUnusedImagesToTrash()
            model.startAutoBackup()
            QuickNote.shared.start(model: model)
            model.syncReminders()
            if model.selectedBoard == nil { model.selectedBoard = boards.first?.uid }
            SelfTest.runIfRequested(model: model)
            Bench.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model)
        }
    }

    @ViewBuilder
    private var detail: some View {
        @Bindable var model = model
        if let board = boards.first(where: { $0.uid == model.selectedBoard }) {
            ZStack {
                BoardCanvas(board: board)
                    .ignoresSafeArea(edges: .top)
                if board.cards.allSatisfy({ $0.inInbox || $0.isDeleted }) { EmptyBoardHint() }
                // Layout nah an gewohnten Board-Apps: Pfad und Werkzeuge links, Fach rechts.
                VStack(alignment: .leading, spacing: Space.sm) {
                    PathBar(board: board)
                    ToolRail()
                }
                .padding(Space.md)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if model.drawMode {
                    DrawPalette()
                        .padding(Space.md)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                if model.inboxOpen {
                    InboxPanel(board: board)
                        .padding(Space.md)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .navigationTitle(board.name)
            .toolbar { BoardToolbar(board: board) }
            .inspector(isPresented: $model.inspectorOpen) { InspectorView() }
        } else if boards.isEmpty {
            ContentUnavailableView {
                Label("Noch keine Boards", systemImage: "square.on.square")
            } description: {
                Text("Ein Board ist eine freie Fläche für Notizen, Bilder und Links.")
            } actions: {
                Button("Neues Board") { model.addBoard() }
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle("Pinnwerk")
        } else {
            ContentUnavailableView("Kein Board ausgewählt", systemImage: "sidebar.left")
                .navigationTitle("Pinnwerk")
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { model.boardToDelete != nil }, set: { if !$0 { model.boardToDelete = nil } })
    }

    private var deleteTitle: String {
        guard let board = model.board(model.boardToDelete) else { return "" }
        return "„\(board.name)“ löschen?"
    }

    private func deleteMessage(_ board: Board) -> String {
        let n = BoardTree.cardCount(of: board)
        let subs = BoardTree.descendants(of: board, in: model.container.mainContext).count
        var what = n == 0 ? "Das Board wird" : n == 1 ? "Das Board und seine Karte werden" : "Das Board und seine \(n) Karten werden"
        if subs > 0 {
            what = subs == 1 ? "Das Board, seine Karten und sein Unterboard werden" : "Das Board, seine Karten und seine \(subs) Unterboards werden"
        }
        return "\(what) in den Papierkorb gelegt. Dort kannst du es \(Trash.keepDays) Tage lang zurückholen."
    }
}

/// Hinweis auf einem leeren Board (UX 6). Klicks gehen durch auf die Fläche,
/// nur der Knopf fängt sie ab.
private struct EmptyBoardHint: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.md) {
            Text("Doppelklicke, um eine Textkarte anzulegen, oder ziehe Werkzeuge, Bilder und Links hierher.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .allowsHitTesting(false)
            Button("Neue Textkarte") { model.canvas?.createTextCardInCenter() }
        }
        // Eine ruhige Fläche hinter dem Hinweis, damit das Punktraster den Text nicht kreuzt.
        .padding(Space.xl)
        .background(Color(nsColor: CardPalette.board), in: .rect(cornerRadius: Space.md))
    }
}

/// Symbolleiste über der Fläche: Zoom und das Fach „Unsortiert“. Neue Karten kommen aus der
/// Werkzeugleiste links an der Fläche.
private struct BoardToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model
    let board: Board

    var body: some ToolbarContent {
        ToolbarItem {
            Menu("\(model.zoomPercent) %") {
                Button("Vergrößern") { model.canvas?.zoomStep(up: true) }
                Button("Verkleinern") { model.canvas?.zoomStep(up: false) }
                Button("Originalgröße") { model.canvas?.zoomToActualSize() }
                Button("Alles zeigen") { model.canvas?.zoomToFit() }
            }
            .help("Zoomstufe ändern")
            .accessibilityLabel("Zoomstufe, \(model.zoomPercent) Prozent")
            .monospacedDigit()
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            let count = board.cards.filter { $0.inInbox && !$0.isDeleted }.count
            Button {
                model.inboxOpen.toggle()
            } label: {
                Label(count == 0 ? "Unsortiert" : "Unsortiert \(count)", systemImage: model.inboxOpen ? "tray.fill" : "tray")
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
            }
            .help(model.inboxOpen ? "Das Fach „Unsortiert“ schließen (⇧⌘U)" : "Das Fach „Unsortiert“ öffnen: Karten ablegen, die noch keinen Platz haben (⇧⌘U)")
            .accessibilityLabel(count == 1 ? "Unsortiert, 1 Karte" : "Unsortiert, \(count) Karten")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button {
                model.inspectorOpen.toggle()
            } label: {
                Label("Informationen", systemImage: "sidebar.right")
            }
            .help(model.inspectorOpen ? "Den Informationsbereich ausblenden (⌥⌘I)" : "Den Informationsbereich einblenden: Farbe, Fälligkeit und Farbwert der ausgewählten Karte (⌥⌘I)")
        }
    }
}

/// Die Seitenleiste mit allen Boards (S-001 bis S-004).
private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    let boards: [Board]

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selectedBoard) {
            Section("Boards") {
                ForEach(boards.filter { !$0.isNested }) { board in
                    BoardNode(board: board)
                }
                .onMove { model.moveBoards(from: $0, to: $1) }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        .onKeyPress(.return) {
            guard model.renamingBoard == nil, let id = model.selectedBoard else { return .ignored }
            model.renamingBoard = id
            return .handled
        }
        .onKeyPress(keys: [.delete]) { press in
            guard model.renamingBoard == nil, press.modifiers.contains(.command) else { return .ignored }
            model.askToDelete(model.selectedBoard)
            return .handled
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Neues Board", systemImage: "plus") { model.addBoard() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Ein neues Board anlegen (⌘N)")
                Spacer()
                Button("Papierkorb", systemImage: model.trashCount() == 0 ? "trash" : "trash.fill") {
                    model.trashOpen = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Gelöschte Karten und Boards ansehen und zurückholen")
            }
            .padding(Space.sm)
        }
    }
}

struct BoardRow: View {
    @Environment(AppModel.self) private var model
    let board: Board
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Label {
            if model.renamingBoard == board.uid {
                TextField("Boardname", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onAppear {
                        draft = board.name
                        focused = true
                    }
                    .onSubmit { model.rename(board.uid, to: draft) }
                    .onExitCommand { model.renamingBoard = nil }
                    .onChange(of: focused) { _, now in
                        if !now, model.renamingBoard == board.uid { model.rename(board.uid, to: draft) }
                    }
                    .accessibilityLabel("Boardname")
            } else {
                Text(board.name)
                    .lineLimit(1)
                    .help(board.name)
            }
        } icon: {
            // S-043: Symbol und Farbe des Boards, damit man Boards auf einen Blick findet.
            Image(systemName: BoardSymbol.resolved(board.symbol))
                .foregroundStyle(CardColor.forBoard(raw: board.color, id: board.uid).inkColor)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.renamingBoard = board.uid })
        .contextMenu {
            Button("Umbenennen") { model.renamingBoard = board.uid }
            Menu("Farbe") {
                Button("Automatisch") { model.setColor(nil, of: board) }
                ForEach(CardColor.allCases, id: \.self) { color in
                    Button(color.title) { model.setColor(color, of: board) }
                }
            }
            Menu("Symbol") {
                ForEach(BoardSymbol.all, id: \.name) { item in
                    Button(item.title, systemImage: item.name) { model.setSymbol(item.name, of: board) }
                }
            }
            if let canvas = model.canvas, canvas.board != nil, canvas.board?.uid != board.uid {
                Button("Verknüpfung erstellen") { canvas.createShortcut(to: board.uid) }
            }
            if !board.isNested {
                Divider()
                Button("Board löschen …") { model.askToDelete(board.uid) }
            }
        }
        .accessibilityAction(named: "Nach oben") { move(-1) }
        .accessibilityAction(named: "Nach unten") { move(1) }
    }

    private func move(_ step: Int) {
        let list = model.topBoards()
        guard let i = list.firstIndex(where: { $0.uid == board.uid }) else { return }
        let target = i + step
        guard target >= 0, target < list.count else { return }
        model.moveBoards(from: [i], to: step > 0 ? target + 1 : target)
    }
}
