import AppKit
import SwiftUI
import PinnwerkKit

/// Werkzeugleiste links an der Fläche (S-031): jede Kartenart als Symbol mit kurzem Wort.
/// Klicken legt die Karte in die Mitte, Ziehen legt sie dort ab, wo man loslässt.
/// Eigene Leiste statt Symbolleiste, weil Werkzeuge zum Herausziehen nah an der Fläche liegen müssen.
struct ToolRail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.xs) {
            ForEach(BoardCanvasView.Tool.allCases) { tool in
                ToolButton(tool: tool)
                if tool == .sticker || tool == .pen || tool == .column {
                    Divider().frame(width: 32).padding(.vertical, Space.xs)
                }
            }
        }
        .padding(Space.xs)
        .glassEffect(.regular, in: .rect(cornerRadius: Space.md))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Werkzeuge")
    }
}

private struct ToolButton: View {
    @Environment(AppModel.self) private var model
    let tool: BoardCanvasView.Tool
    @State private var hovering = false

    /// Das Werkzeug „Pfeil“ bleibt an, bis man es beendet; dann ist es hinterlegt.
    private var active: Bool { (tool == .arrow && model.arrowMode) || (tool == .pen && model.drawMode) }

    /// Farbiges Symbol (Phase 10); „Notiz“ zeigt die Farbe des nächsten Zettels.
    private var symbolColor: Color {
        if active { return .accentColor }
        if tool == .note { return model.noteColor.inkColor }
        if tool == .pen { return model.drawTool.pen.flatMap(model.penColor)?.inkColor ?? .primary }
        return tool.color?.inkColor ?? .primary
    }

    var body: some View {
        let base = VStack(spacing: 2) {
            Image(systemName: tool.symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(symbolColor)
                .frame(height: 20)
            Text(tool.title)
                .font(.system(size: 10))
                .foregroundStyle(.primary)
        }
        .frame(width: 48, height: 40)
        .background(active ? Color.accentColor.opacity(0.18) : hovering ? Color.primary.opacity(0.08) : .clear,
                    in: .rect(cornerRadius: Space.sm))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture { model.canvas?.use(tool) }
        .help(tool.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Werkzeug \(tool.title)")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.canvas?.use(tool) }
        switch tool {
        case .arrow, .pen:
            // Pfeile zieht man zwischen Karten, Striche zeichnet man: nichts zum Ablegen.
            base
        case .note:
            base
                .onDrag { NSItemProvider(object: tool.dragString as NSString) }
                .contextMenu {
                    ForEach(CardColor.allCases, id: \.self) { color in
                        Button(color.title) {
                            model.noteColor = color
                            model.canvas?.createNote(color: color)
                        }
                    }
                }
                .accessibilityAction(named: "Farbe wählen") {}
        case .shape:
            // Klick: die zuletzt gewählte Form; Rechtsklick wählt eine andere (S-060).
            base
                .onDrag { NSItemProvider(object: tool.dragString as NSString) }
                .contextMenu {
                    ForEach(ShapeKind.allCases, id: \.self) { shape in
                        Button(shape.title, systemImage: shape.symbol) { model.canvas?.createShape(shape) }
                    }
                }
        default:
            base.onDrag { NSItemProvider(object: tool.dragString as NSString) }
        }
    }
}

/// Pfadleiste oben links (S-032): der Weg zum gezeigten Unterboard, zum Zurückspringen.
struct PathBar: View {
    @Environment(AppModel.self) private var model
    let board: Board

    var body: some View {
        let path = model.path(to: board)
        if path.count > 1 {
            HStack(spacing: Space.xs) {
                ForEach(Array(path.dropLast()), id: \.uid) { item in
                    Button(item.name) { model.open(item.uid) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("Zum Board „\(item.name)“ (⌘↑ geht eine Ebene höher)")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                Text(board.name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs + 2)
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Pfad")
        }
    }
}

/// Fach „Unsortiert“ oben rechts (S-036): Karten, die noch keinen Platz haben.
struct InboxPanel: View {
    @Environment(AppModel.self) private var model
    let board: Board

    private var items: [Card] {
        board.cards.filter { !$0.isDeleted && $0.modelContext != nil && $0.inInbox }
            .sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    var body: some View {
        let items = self.items
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Label("Unsortiert", systemImage: "tray")
                    .font(.headline)
                Text("\(items.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("Schließen", systemImage: "xmark") { model.inboxOpen = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Das Fach „Unsortiert“ schließen (⇧⌘U)")
            }
            if items.isEmpty {
                Text("Ziehe Karten hierher, die du später einordnen willst.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .center)
                    .multilineTextAlignment(.center)
            } else {
                ScrollView {
                    VStack(spacing: Space.xs) {
                        ForEach(items) { card in InboxRow(card: card) }
                    }
                }
                .frame(maxHeight: 320)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.md)
        .frame(width: 260)
        .glassEffect(.regular, in: .rect(cornerRadius: Space.md))
        .overlay {
            RoundedRectangle(cornerRadius: Space.md)
                .strokeBorder(Color.accentColor, lineWidth: model.inboxHover ? 3 : 0)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { model.inboxFrame = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { _, frame in model.inboxFrame = frame }
            }
        }
        .onDisappear { model.inboxFrame = .zero }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Unsortiert, \(items.count) Karten")
    }
}

private struct InboxRow: View {
    @Environment(AppModel.self) private var model
    let card: Card

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(title)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs + 2)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: Space.sm))
        .contentShape(.rect)
        .onTapGesture(count: 2) { model.canvas?.takeFromInbox(card.uid) }
        .onDrag { NSItemProvider(object: (BoardCanvasView.inboxDragPrefix + card.uid.uuidString) as NSString) }
        .contextMenu {
            Button("Auf die Fläche legen") { model.canvas?.takeFromInbox(card.uid) }
            Divider()
            Button("Löschen") { model.canvas?.deleteFromInbox(card.uid) }
        }
        .help("Auf die Fläche ziehen oder doppelklicken")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAction(named: "Auf die Fläche legen") { model.canvas?.takeFromInbox(card.uid) }
        .accessibilityAction(named: "Löschen") { model.canvas?.deleteFromInbox(card.uid) }
    }

    private var symbol: String {
        switch card.kind {
        case .text: card.color.isEmpty ? "text.alignleft" : "note.text"
        case .image: "photo"
        case .link: "link"
        case .board: "square.on.square"
        case .shortcut: "arrow.up.forward.square"
        case .column: "rectangle.split.1x2"
        case .arrow: "arrow.up.right"
        case .stroke: "scribble"
        case .audio: "music.note"
        case .tasks: "checklist"
        case .swatch: "paintpalette"
        case .sticker: "face.smiling"
        case .shape: ShapeKind.named(card.shape).symbol
        case .frame: "rectangle.dashed"
        case .table: "tablecells"
        case .timeline: "calendar.day.timeline.left"
        case .kanban: "rectangle.split.3x1"
        }
    }

    private var title: String {
        switch card.kind {
        case .text: card.text.split(separator: "\n").first.map(String.init) ?? "Textkarte"
        case .image: card.text.isEmpty ? "Bild" : card.text
        case .link: LinkAddress.displayTitle(title: card.linkTitle, address: card.linkURL)
        case .board, .shortcut: card.refBoard.flatMap { model.board($0)?.name } ?? "Board"
        case .column: card.text.isEmpty ? "Spalte" : card.text
        case .arrow: "Pfeil"
        case .stroke: "Strich"
        case .audio: card.text.isEmpty ? "Audio" : card.text
        case .tasks: TaskList.decode(card.items).first?.text ?? "Aufgabenliste"
        case .swatch: card.text.isEmpty ? card.swatch : card.text
        case .sticker: "Sticker \(card.text)"
        case .shape: card.text.split(separator: "\n").first.map(String.init) ?? ShapeKind.named(card.shape).title
        case .frame: card.text.isEmpty ? "Rahmen" : card.text
        case .table: card.text.split(separator: "\n").first.map { $0.replacingOccurrences(of: "\t", with: " · ") } ?? "Tabelle"
        case .timeline: card.text.split(separator: "\n").first.map(String.init) ?? "Zeitstrahl"
        case .kanban: "Kanban"
        }
    }
}

/// Ein Board in der Seitenleiste, mit seinen Unterboards zum Aufklappen (S-032).
struct BoardNode: View {
    @Environment(AppModel.self) private var model
    let board: Board

    var body: some View {
        let children = model.children(of: board)
        if children.isEmpty {
            BoardRow(board: board).tag(board.uid)
        } else {
            DisclosureGroup(isExpanded: expanded) {
                ForEach(children, id: \.uid) { child in
                    AnyView(BoardNode(board: child))
                }
            } label: {
                BoardRow(board: board).tag(board.uid)
            }
        }
    }

    private var expanded: Binding<Bool> {
        Binding(get: { model.expandedBoards.contains(board.uid) },
                set: { open in
                    if open { model.expandedBoards.insert(board.uid) } else { model.expandedBoards.remove(board.uid) }
                })
    }
}

/// Stiftleiste unten auf der Fläche, solange das Werkzeug „Stift“ an ist (S-044 bis S-046):
/// drei Stifte, der Radierer, die Farben des gewählten Stifts und „Fertig“.
/// Schwebende Leiste statt Sheet, weil man sie beim Zeichnen immer wieder braucht.
struct DrawPalette: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tool = model.drawTool
        let current = tool.pen.flatMap(model.penColor)
        HStack(spacing: Space.xs) {
            ForEach(DrawTool.allCases) { item in
                DrawToolButton(tool: item, selected: item == tool,
                               color: item.pen.flatMap(model.penColor))
            }
            Divider().frame(height: 24).padding(.horizontal, Space.xs)
            ForEach([CardColor?.none] + CardColor.allCases.map(Optional.some), id: \.self) { color in
                ColorDot(color: color, selected: tool.pen != nil && color == current) {
                    model.canvas?.choosePenColor(color)
                }
            }
            .disabled(tool.pen == nil)
            .opacity(tool.pen == nil ? 0.35 : 1)
            Divider().frame(height: 24).padding(.horizontal, Space.xs)
            Button("Fertig") { model.canvas?.setDrawMode(false) }
                .help("Zeichnen beenden (Esc)")
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stifte")
    }
}

private struct DrawToolButton: View {
    @Environment(AppModel.self) private var model
    let tool: DrawTool
    let selected: Bool
    let color: CardColor?
    @State private var hovering = false

    var body: some View {
        Image(systemName: tool.symbol)
            .font(.system(size: 15))
            .foregroundStyle(selected ? Color.accentColor : tool.pen == nil ? Color.primary : color?.inkColor ?? .primary)
            .frame(width: 32, height: 28)
            .background(selected ? Color.accentColor.opacity(0.18) : hovering ? Color.primary.opacity(0.08) : .clear,
                        in: .rect(cornerRadius: Space.sm))
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .onTapGesture { model.canvas?.chooseDrawTool(tool) }
            .help(tool.help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tool.title)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.canvas?.chooseDrawTool(tool) }
    }
}

/// Ein Farbtupfer in der Stiftleiste; „ohne Farbe“ ist schwarz bzw. im Dunkelmodus weiß.
private struct ColorDot: View {
    @Environment(\.colorScheme) private var scheme
    let color: CardColor?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color.map { Color(nsColor: CardPalette.pen($0)) } ?? (scheme == .dark ? .white : .black))
                .frame(width: 16, height: 16)
                .padding(Space.xs)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(color.map { "Farbe \($0.title)" } ?? "Ohne Farbe (schwarz, im Dunkelmodus weiß)")
        .accessibilityLabel(color?.title ?? "Ohne Farbe")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
