import SwiftUI
import PinnwerkKit

/// Informationsbereich rechts (S-053, ⌥⌘I): zeigt die ausgewählte Karte und ändert, was die
/// Karte selbst nicht zeigt, etwa Fälligkeit und Erinnerung einer Aufgabe oder den Farbwert
/// einer Farbkarte. Ein Inspector, weil man ihn neben der Arbeit offen lässt (UX: Surface).
struct InspectorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let cards = model.selectedCards.compactMap { model.canvas?.cards[$0] }
        Group {
            if cards.isEmpty, let board = model.currentBoard {
                // Ohne Auswahl: das Board selbst (S-058).
                Form {
                    Section {
                        LabeledContent("Board", value: board.name)
                    } footer: {
                        Text("Wähle eine Karte, um hier Farbe, Schrift oder Fälligkeit zu ändern.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    BackgroundSection(board: board)
                }
                .formStyle(.grouped)
            } else if cards.isEmpty {
                ContentUnavailableView {
                    Label("Keine Karte ausgewählt", systemImage: "info.circle")
                } description: {
                    Text("Wähle eine Karte auf der Fläche, um hier Farbe, Fälligkeit oder Farbwert zu ändern.")
                }
            } else {
                Form {
                    Section {
                        LabeledContent("Art", value: cards.count == 1 ? Self.kindTitle(cards[0]) : "\(cards.count) Karten")
                    }
                    if cards.count == 1, cards[0].kind == .tasks {
                        TaskSection(card: cards[0])
                    }
                    if cards.count == 1, cards[0].kind == .swatch {
                        SwatchSection(card: cards[0])
                    }
                    if cards.count == 1, cards[0].kind == .shape {
                        Section("Form") { ShapeRow(card: cards[0]) }
                    }
                    if cards.count == 1, cards[0].kind == .sticker {
                        Section("Emoji") { StickerRow(card: cards[0]) }
                    }
                    if cards.contains(where: { Self.colorable($0.kind) }) {
                        Section("Farbe") { ColorRow(cards: cards) }
                    }
                    if cards.contains(where: { CardFont.applies(to: $0.kind) }) {
                        Section("Schrift") { FontRow(cards: cards) }
                    }
                    Section {
                        Toggle("Position fixieren", isOn: Binding(
                            get: { cards.allSatisfy(\.locked) },
                            set: { lock in if lock != cards.allSatisfy(\.locked) { model.canvas?.toggleLock() } }))
                            .help("Fixierte Karten lassen sich nicht verschieben oder in der Größe ändern")
                    }
                }
                .formStyle(.grouped)
            }
        }
        .inspectorColumnWidth(min: 240, ideal: 264, max: 360)
    }

    static func colorable(_ kind: CardKind) -> Bool {
        [.text, .link, .column, .stroke, .audio, .tasks, .shape, .frame, .table, .timeline, .kanban].contains(kind)
    }

    static func kindTitle(_ card: Card) -> String {
        switch card.kind {
        case .text: card.color.isEmpty ? "Textkarte" : "Notizzettel"
        case .image: "Bildkarte"
        case .link: "Linkkarte"
        case .board: "Unterboard"
        case .shortcut: "Verknüpfung"
        case .column: "Spalte"
        case .arrow: "Pfeil"
        case .stroke: "Strich"
        case .audio: card.spotifyURI == nil ? "Audiokarte" : "Spotify-Karte"
        case .tasks: "Aufgabenliste"
        case .swatch: "Farbkarte"
        case .sticker: "Sticker"
        case .shape: "Form: \(ShapeKind.named(card.shape).title)"
        case .frame: "Rahmen"
        case .table: "Tabelle"
        case .timeline: "Zeitstrahl"
        case .kanban: "Kanban"
        }
    }
}

/// Die Kartenfarben als Punkte, wie in der Stiftleiste.
private struct ColorRow: View {
    @Environment(AppModel.self) private var model
    let cards: [Card]

    var body: some View {
        let colors = Set(cards.filter { InspectorView.colorable($0.kind) }.map(\.color))
        let current = colors.count == 1 ? colors.first : nil
        HStack(spacing: Space.xs) {
            ForEach([CardColor?.none] + CardColor.allCases.map(Optional.some), id: \.self) { color in
                let raw = color?.rawValue ?? ""
                Button {
                    model.canvas?.setColor(color)
                } label: {
                    Circle()
                        .fill(color.map { Color(nsColor: CardPalette.ink($0)) } ?? Color(nsColor: .controlBackgroundColor))
                        .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor)))
                        .frame(width: 16, height: 16)
                        .padding(Space.xs)
                        .overlay(Circle().strokeBorder(current == raw ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .help(color.map { "Farbe \($0.title)" } ?? "Ohne Farbe")
                .accessibilityLabel(color?.title ?? "Ohne Farbe")
                .accessibilityAddTraits(current == raw ? .isSelected : [])
            }
        }
    }
}

/// Aufgaben mit Häkchen, Fälligkeit und Erinnerung (S-050, S-051).
private struct TaskSection: View {
    @Environment(AppModel.self) private var model
    let card: Card

    var body: some View {
        let items = TaskList.decode(card.items)
        Section {
            if items.isEmpty {
                Text("Keine Aufgaben").foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Toggle(isOn: Binding(get: { item.done }, set: { _ in model.canvas?.toggleTask(card.uid, index: index) })) {
                        Text(item.text.isEmpty ? "Aufgabe" : item.text)
                            .strikethrough(item.done)
                            .foregroundStyle(item.done ? .secondary : .primary)
                            .lineLimit(2)
                            .help(item.text)
                    }
                    .toggleStyle(.checkbox)
                    HStack(spacing: Space.sm) {
                        Toggle("Fällig", isOn: Binding(
                            get: { item.due != nil },
                            set: { on in update(index, name: on ? "Fälligkeit setzen" : "Fälligkeit entfernen") { $0.due = on ? TaskList.defaultDue() : nil } }))
                            .toggleStyle(.checkbox)
                        if let due = item.due {
                            DatePicker("Fällig am", selection: Binding(
                                get: { due },
                                set: { date in update(index, name: "Fälligkeit ändern", coalesce: true) { $0.due = date } }),
                                       displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .controlSize(.small)
                        }
                    }
                    .padding(.leading, Space.xl)
                    if item.due != nil {
                        Toggle("Erinnern", isOn: Binding(
                            get: { item.remind },
                            set: { on in update(index, name: on ? "Erinnerung an" : "Erinnerung aus") { $0.remind = on } }))
                            .toggleStyle(.checkbox)
                            .padding(.leading, Space.xl)
                            .help("Zur Fälligkeit mit einer Mitteilung von macOS erinnern")
                    }
                }
                .padding(.vertical, Space.xs)
            }
        } header: {
            Text("Aufgaben")
        } footer: {
            Text(TaskList.summary(items)).foregroundStyle(.secondary)
        }
    }

    private func update(_ index: Int, name: String, coalesce: Bool = false, _ change: (inout TaskItem) -> Void) {
        var items = TaskList.decode(card.items)
        guard items.indices.contains(index) else { return }
        change(&items[index])
        model.canvas?.setTaskItems(card.uid, items, name: name, coalesce: coalesce)
    }
}

/// Farbe einer Farbkarte: Farbwähler, Wert in HEX, RGB oder HSL, Pipette (S-052).
private struct SwatchSection: View {
    @Environment(AppModel.self) private var model
    let card: Card
    @State private var draft = ""
    @State private var invalid = false
    @FocusState private var editing: Bool

    var body: some View {
        let color = SwatchColor(hex: card.swatch) ?? SwatchColor(hex: SwatchLayout.defaultHex)!
        let format = SwatchFormat.named(card.swatchFormat)
        Section("Farbwert") {
            ColorPicker("Farbe", selection: Binding(
                get: { Color(.sRGB, red: color.r, green: color.g, blue: color.b) },
                set: { new in
                    guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
                    model.canvas?.setSwatch(card.uid, SwatchColor(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent)), coalesce: true)
                }), supportsOpacity: false)
            TextField("Wert", text: $draft)
                .monospacedDigit()
                .focused($editing)
                .onSubmit(apply)
                .onChange(of: editing) { _, now in if !now { apply() } }
                .help("HEX (#4A90D9), rgb(74, 144, 217) oder hsl(211, 65%, 57%)")
            if invalid {
                Label("Unbekannter Farbwert. Schreibe zum Beispiel #4A90D9 oder rgb(74, 144, 217).", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            Picker("Format", selection: Binding(get: { format }, set: { model.canvas?.setSwatchFormat(card.uid, $0) })) {
                ForEach(SwatchFormat.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Button("Aufnehmen", systemImage: "eyedropper") { model.canvas?.sampleColor(for: card.uid) }
                    .help("Mit der Pipette eine Farbe irgendwo auf dem Bildschirm aufnehmen")
                Spacer()
                Button("Kopieren", systemImage: "doc.on.doc") { model.canvas?.copySwatchValue(card.uid) }
                    .help("Den Farbwert im gewählten Format kopieren")
            }
        }
        .onAppear { draft = color.text(format) }
        .onChange(of: card.swatch) { if !editing { draft = (SwatchColor(hex: card.swatch) ?? color).text(SwatchFormat.named(card.swatchFormat)) } }
        .onChange(of: card.swatchFormat) { if !editing { draft = color.text(SwatchFormat.named(card.swatchFormat)) } }
        .onChange(of: card.uid) { draft = color.text(format); invalid = false }
    }

    private func apply() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard let parsed = SwatchColor.parse(text) else {
            invalid = !text.isEmpty
            return
        }
        invalid = false
        model.canvas?.setSwatch(card.uid, parsed)
        draft = parsed.text(SwatchFormat.named(card.swatchFormat))
    }
}

/// Schriftart (S-061) als Segmente.
private struct FontRow: View {
    @Environment(AppModel.self) private var model
    let cards: [Card]

    var body: some View {
        let fonts = Set(cards.filter { CardFont.applies(to: $0.kind) }.map(\.font))
        Picker("Schrift", selection: Binding(
            get: { fonts.count == 1 ? CardFont.named(fonts.first ?? "") : nil },
            set: { if let f = $0 { model.canvas?.setFont(f) } })) {
            ForEach(CardFont.allCases, id: \.self) { f in
                Text(f.title).tag(Optional(f))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

/// Form einer Formkarte (S-060).
private struct ShapeRow: View {
    @Environment(AppModel.self) private var model
    let card: Card

    var body: some View {
        Picker("Form", selection: Binding(
            get: { ShapeKind.named(card.shape) },
            set: { model.canvas?.setShape($0) })) {
            ForEach(ShapeKind.allCases, id: \.self) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
        }
    }
}

/// Emoji eines Stickers (S-059).
private struct StickerRow: View {
    @Environment(AppModel.self) private var model
    let card: Card

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: Space.xs), count: 6), spacing: Space.xs) {
            ForEach(StickerSet.all, id: \.self) { emoji in
                Button {
                    model.canvas?.setSticker(card.uid, emoji)
                } label: {
                    Text(emoji)
                        .font(.system(size: 18))
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .fill(card.text == emoji ? Color.accentColor.opacity(0.25) : .clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(emoji)
            }
        }
        Button("Anderes Emoji …") { model.canvas?.showStickerPicker(for: card.uid) }
    }
}
