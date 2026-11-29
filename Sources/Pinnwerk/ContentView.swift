import SwiftData
import SwiftUI
import PinnwerkKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Board.sortIndex) private var boards: [Board]

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .task {
            SeedData.insertIfRequested(into: model)
            if model.selectedBoard == nil { model.selectedBoard = boards.first?.uid }
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model)
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(selection: $model.selectedBoard) {
            Section("Boards") {
                ForEach(boards) { board in
                    Label(board.name, systemImage: "square.on.square")
                        .lineLimit(1)
                        .help(board.name)
                        .tag(board.uid)
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 220)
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

    @ViewBuilder
    private var detail: some View {
        if let board = boards.first(where: { $0.uid == model.selectedBoard }) {
            BoardPlaceholder(board: board)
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
}

/// Platzhalter für die Fläche. Die zoombare Fläche kommt in Phase 5 (S-005 ff.).
struct BoardPlaceholder: View {
    let board: Board

    var body: some View {
        ContentUnavailableView {
            Label(board.name, systemImage: "square.dashed")
        } description: {
            Text(board.cards.isEmpty
                 ? "Doppelklicke, um eine Textkarte anzulegen, oder ziehe Bilder und Links hierher."
                 : "\(board.cards.count) Karten")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(board.name)
    }
}
