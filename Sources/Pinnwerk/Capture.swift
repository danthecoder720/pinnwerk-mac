import AppKit
import Carbon.HIToolbox
import SwiftUI
import PinnwerkKit

// Schneller erfassen (S-071 bis S-073): Schnell-Notiz von überall, Teilen-Menü und
// Kurzbefehle. Alles landet im Fach „Unsortiert“ des zuletzt gezeigten Boards.

extension AppModel {
    /// Das Board, dessen Fach „Unsortiert“ neue Notizen bekommt: das gezeigte, sonst das erste.
    /// Ohne Board entsteht eines.
    func inboxBoard() -> Board {
        if let board = currentBoard { return board }
        if let first = topBoards().first {
            selectedBoard = first.uid
            return first
        }
        return addBoard(rename: false)
    }

    /// Eine Karte in „Unsortiert“ ablegen. `text`: Notiz; eine einzelne Web-Adresse wird eine Linkkarte.
    @discardableResult
    func addToInbox(text: String, link: URL? = nil, title: String = "", imageData: Data? = nil, board target: Board? = nil) -> Card? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let board = target ?? inboxBoard()
        let context = container.mainContext
        let order = (board.cards.filter { !$0.isDeleted && $0.inInbox }.map(\.order).max() ?? -1) + 1
        let card: Card
        if let imageData, let item = try? images.importData(imageData) {
            let size = NSImage(data: imageData)?.size ?? CGSize(width: 240, height: 180)
            let width = 240.0
            let height = size.width > 0 ? max(40, width * size.height / size.width) : 180
            card = Card(kind: .image, x: 0, y: 0, width: width, height: height)
            card.imageFile = item.fileName
            card.text = trimmed
        } else if let url = link ?? LinkAddress.strict(trimmed) {
            card = Card(kind: .link, x: 0, y: 0, width: CardGeometry.linkCardSize.width, height: CardGeometry.linkCardSize.height)
            card.linkURL = url.absoluteString
            card.linkTitle = title.isEmpty && link != nil ? trimmed : title
        } else {
            guard !trimmed.isEmpty else { return nil }
            card = Card(kind: .text, x: 0, y: 0, width: CardGeometry.textCardSize.width,
                        height: CardEditor.height(for: trimmed, width: CardGeometry.textCardSize.width) + 2 * CardLayer.textInset.height)
            card.text = trimmed
        }
        card.inInbox = true
        card.order = order
        context.insert(card)
        card.board = board
        saveNow()
        canvas?.updateAccessibility()
        return card
    }
}

// MARK: Schnell-Notiz (S-071)

/// Globales Tastenkürzel ⌃⌥N und das kleine Fenster dazu.
@MainActor
final class QuickNote {
    static let shared = QuickNote()
    static let enabledKey = "quickNoteEnabled"
    /// Anzeige des Kürzels, wie im Menü.
    static let shortcutText = "⌃⌥N"

    weak var model: AppModel?
    private(set) var panel: NSPanel?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    /// Ob das Kürzel beim System angemeldet ist (für Einstellungen und Selbsttest).
    private(set) var registered = false

    /// An, solange man es nicht ausschaltet. Testläufe melden kein Kürzel an.
    static var enabled: Bool {
        get { Store.isOverridden ? false : UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set {
            guard !Store.isOverridden else { return }
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            if newValue { shared.register() } else { shared.unregister() }
        }
    }

    func start(model: AppModel) {
        self.model = model
        if Self.enabled { register() }
    }

    func register() {
        guard hotKey == nil else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                // Kommt auf dem Hauptthread an (Ereignisschleife der App).
                MainActor.assumeIsolated { QuickNote.shared.toggle() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x50_57_4E_4B), id: 1) // „PWNK“
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        registered = status == noErr
        if !registered { hotKey = nil }
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        registered = false
    }

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    /// Kleines Fenster über allem, auch über Vollbild-Apps. Pinnwerk kommt dabei nicht nach vorne.
    func show() {
        guard let model else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let view = QuickNoteView(boardName: model.inboxBoardName) { [weak self] text in
            self?.save(text)
        } onCancel: { [weak self] in
            self?.close()
        }
        panel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameTopLeftPoint(CGPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - f.height * 0.22))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func save(_ text: String) {
        close()
        guard let model, let card = model.addToInbox(text: text) else { return }
        model.showNotice("In „Unsortiert“ von „\(card.board?.name ?? "Board")“ gelegt")
    }

    private func makePanel() -> NSPanel {
        let panel = QuickNotePanel(contentRect: CGRect(x: 0, y: 0, width: 440, height: 160),
                                   styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
                                   backing: .buffered, defer: false)
        panel.title = "Schnell-Notiz"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.identifier = NSUserInterfaceItemIdentifier("quicknote")
        // Nur Schließen ergibt hier Sinn.
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        return panel
    }
}

/// Ein Panel, das die Tastatur bekommt, ohne Pinnwerk nach vorne zu holen.
private final class QuickNotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

extension AppModel {
    var inboxBoardName: String { currentBoard?.name ?? topBoards().first?.name ?? "Neues Board" }
}

struct QuickNoteView: View {
    let boardName: String
    let onSave: (String) -> Void
    let onCancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label("Schnell-Notiz", systemImage: "square.and.pencil")
                .font(.headline)
            TextField("Was möchtest du festhalten?", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title3)
                .lineLimit(3...6)
                .focused($focused)
                .onSubmit { submit() }
            Text("↩ legt die Notiz in „Unsortiert“ von „\(boardName)“, ⌥↩ beginnt eine neue Zeile, Esc schließt.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.xl)
        .frame(width: 440, alignment: .leading)
        .onExitCommand { onCancel() }
        .onAppear { focused = true }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { onCancel() } else { onSave(trimmed) }
    }
}

// MARK: Teilen-Menü (S-072)

/// Die Erweiterung „An Pinnwerk senden“ legt die Inhalte in eine eigene Zwischenablage und
/// öffnet `pinnwerk://share`. Pinnwerk holt sie dort ab und leert sie.
enum ShareInbox {
    static let pasteboardName = NSPasteboard.Name("com.danielhengst.pinnwerk.share")
    static let scheme = "pinnwerk"

    /// Was die Erweiterung abgelegt hat, als Karten in „Unsortiert“. Gibt die Zahl zurück.
    @discardableResult
    static func collect(into model: AppModel) -> Int {
        let pasteboard = NSPasteboard(name: pasteboardName)
        var count = 0
        for item in pasteboard.pasteboardItems ?? [] {
            if let data = item.data(forType: .png) ?? item.data(forType: .tiff) ?? item.data(forType: NSPasteboard.PasteboardType("public.jpeg")) {
                if model.addToInbox(text: "", imageData: data) != nil { count += 1 }
            } else if let raw = item.string(forType: .URL), let url = URL(string: raw), url.scheme != nil {
                let title = item.string(forType: NSPasteboard.PasteboardType("public.url-name")) ?? ""
                if url.isFileURL, let data = try? Data(contentsOf: url), NSImage(data: data) != nil {
                    if model.addToInbox(text: url.deletingPathExtension().lastPathComponent, imageData: data) != nil { count += 1 }
                } else if model.addToInbox(text: title, link: url, title: title) != nil {
                    count += 1
                }
            } else if let text = item.string(forType: .string), model.addToInbox(text: text) != nil {
                count += 1
            }
        }
        pasteboard.clearContents()
        return count
    }

    /// `pinnwerk://share` (Teilen-Menü) und `pinnwerk://note?text=…` (z. B. aus einem Skript).
    static func handle(_ url: URL, model: AppModel) {
        guard url.scheme == scheme else { return }
        switch url.host() {
        case "share":
            let n = collect(into: model)
            if n > 0 { model.showNotice(n == 1 ? "1 Karte in „Unsortiert“ gelegt" : "\(n) Karten in „Unsortiert“ gelegt") }
        case "note":
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "text" }?.value ?? ""
            if model.addToInbox(text: text) != nil { model.showNotice("In „Unsortiert“ gelegt") }
        default:
            break
        }
    }
}
