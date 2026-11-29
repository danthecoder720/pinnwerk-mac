import SwiftData
import SwiftUI
import PinnwerkKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Board.sortIndex) private var boards: [Board]

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar(boards: boards)
        } detail: {
            detail
                .overlay(alignment: .bottom) { NoticeView() }
        }
        .alert(deleteTitle, isPresented: deleteBinding, presenting: model.board(model.boardToDelete)) { board in
            Button("Löschen", role: .destructive) { model.deleteBoard(board) }
            Button("Abbrechen", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: { board in
            Text(deleteMessage(board))
        }
        .sheet(item: $model.linkSheet) { request in
            LinkSheet(request: request)
        }
        .sheet(item: $model.importRequest) { request in
            ImportSheet(request: request)
                .interactiveDismissDisabled()
        }
        .task {
            SeedData.insertIfRequested(into: model)
            model.moveUnusedImagesToTrash()
            if model.selectedBoard == nil { model.selectedBoard = boards.first?.uid }
            SelfTest.runIfRequested(model: model)
            Bench.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let board = boards.first(where: { $0.uid == model.selectedBoard }) {
            BoardCanvas(board: board)
                .overlay {
                    if board.cards.isEmpty { EmptyBoardHint() }
                }
                .navigationTitle(board.name)
                .toolbar { BoardToolbar() }
                .ignoresSafeArea(edges: .top)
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
        let n = board.cards.count
        let what = n == 0 ? "Das Board wird" : n == 1 ? "Das Board und seine Karte werden" : "Das Board und seine \(n) Karten werden"
        return "\(what) endgültig gelöscht. Das kann nicht widerrufen werden."
    }
}

/// Hinweis auf einem leeren Board (UX 6). Klicks gehen durch auf die Fläche,
/// nur der Knopf fängt sie ab.
private struct EmptyBoardHint: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.md) {
            Text("Doppelklicke, um eine Textkarte anzulegen, oder ziehe Bilder und Links hierher.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .allowsHitTesting(false)
            Button("Neue Textkarte") { model.canvas?.createTextCardInCenter() }
        }
        // Eine ruhige Fläche hinter dem Hinweis, damit das Punktraster den Text nicht kreuzt.
        .padding(Space.xl)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: Space.md))
    }
}

private struct BoardToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItemGroup {
            Button("Neue Textkarte", systemImage: "note.text.badge.plus") { model.canvas?.createTextCardInCenter() }
                .help("Eine Textkarte anlegen (⇧⌘N)")
            Button("Neuer Link …", systemImage: "link.badge.plus") { model.askForNewLink() }
                .help("Einen Link auf das Board legen (⇧⌘L)")
            Button("Bild hinzufügen …", systemImage: "photo.badge.plus") { model.canvas?.chooseImages() }
                .help("Ein Bild auf das Board holen (⇧⌘B)")
        }
        ToolbarSpacer(.fixed)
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
                ForEach(boards) { board in
                    BoardRow(board: board)
                        .tag(board.uid)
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
            }
            .padding(Space.sm)
        }
    }
}

private struct BoardRow: View {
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
            Image(systemName: "square.on.square")
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.renamingBoard = board.uid })
        .contextMenu {
            Button("Umbenennen") { model.renamingBoard = board.uid }
            Divider()
            Button("Board löschen …") { model.askToDelete(board.uid) }
        }
        .accessibilityAction(named: "Nach oben") { move(-1) }
        .accessibilityAction(named: "Nach unten") { move(1) }
    }

    private func move(_ step: Int) {
        let list = model.boards()
        guard let i = list.firstIndex(where: { $0.uid == board.uid }) else { return }
        let target = i + step
        guard target >= 0, target < list.count else { return }
        model.moveBoards(from: [i], to: step > 0 ? target + 1 : target)
    }
}
