import AppKit
import Combine
import Foundation
import SwiftData
import PinnwerkKit

/// Zustand, den Menüs, Symbolleiste und Ansichten teilen.
@Observable
final class AppModel {
    let container: ModelContainer
    /// Das ausgewählte Board, über seine feste uid.
    var selectedBoard: UUID? {
        didSet {
            MenuState.shared.update(hasBoard: selectedBoard != nil)
            revealInSidebar(selectedBoard)
        }
    }
    /// Aufgeklappte Boards in der Seitenleiste (S-032).
    var expandedBoards: Set<UUID> = []
    /// Fach „Unsortiert“ offen (S-036), Karten werden gerade darüber gezogen, und wo es liegt
    /// (in Koordinaten der Fläche, oben links).
    var inboxOpen = false
    var inboxHover = false
    /// Werkzeug „Pfeil“ ist an: Ziehen von Karte zu Karte legt Pfeile an (S-041).
    var arrowMode = false
    /// Farbe für neue Notizzettel: die zuletzt gewählte (S-039), über Neustarts gemerkt.
    /// Testläufe (APP_STORE) lesen und schreiben die Einstellung nicht.
    var noteColor: CardColor = Store.isOverridden ? .sand : CardColor.named(UserDefaults.standard.string(forKey: "noteColor") ?? "") ?? .sand {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(noteColor.rawValue, forKey: "noteColor") } }
    }
    /// Werkzeug „Stift“ ist an: Ziehen zeichnet oder radiert (S-044, S-045).
    var drawMode = false
    /// Mindmap-Modus (S-064): Beim Bearbeiten legt Tab eine Kind-Karte an, Return eine Geschwister-Karte.
    var mindmapMode = false {
        didSet { MenuState.shared.update(mindmapMode: mindmapMode) }
    }
    /// Phase 11: Informationsbereich rechts (⌥⌘I), die ausgewählten Karten für ihn und die
    /// Farbe der zuletzt angelegten Farbkarte.
    var inspectorOpen: Bool = Store.isOverridden ? false : UserDefaults.standard.bool(forKey: "inspectorOpen") {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(inspectorOpen, forKey: "inspectorOpen") }
            MenuState.shared.update(inspectorOpen: inspectorOpen)
        }
    }
    var selectedCards: [UUID] = []
    var lastSwatch: String = Store.isOverridden ? SwatchLayout.defaultHex : UserDefaults.standard.string(forKey: "lastSwatch") ?? SwatchLayout.defaultHex {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(lastSwatch, forKey: "lastSwatch") } }
    }
    /// Zuletzt gewählte Form und Formfarbe (S-060), über Neustarts gemerkt (nicht in Testläufen).
    var lastShape: ShapeKind = Store.isOverridden ? .rectangle : ShapeKind.named(UserDefaults.standard.string(forKey: "lastShape") ?? "") {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(lastShape.rawValue, forKey: "lastShape") } }
    }
    var lastShapeColor: CardColor = .sky
    /// Gewählter Stift oder Radierer, über Neustarts gemerkt (nicht in Testläufen).
    var drawTool: DrawTool = Store.isOverridden ? .fineliner : DrawTool(rawValue: UserDefaults.standard.string(forKey: "drawTool") ?? "") ?? .fineliner {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(drawTool.rawValue, forKey: "drawTool") } }
    }
    /// Farbe je Stift (leer = ohne Farbe). Fehlt ein Stift, gilt seine Startfarbe.
    var penColors: [String: String] = Store.isOverridden ? [:] : (UserDefaults.standard.dictionary(forKey: "penColors") as? [String: String]) ?? [:] {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(penColors, forKey: "penColors") } }
    }

    func penColor(_ pen: Pen) -> CardColor? {
        guard let raw = penColors[pen.rawValue] else { return pen.defaultColor }
        return CardColor.named(raw)
    }

    func setPenColor(_ color: CardColor?, for pen: Pen) { penColors[pen.rawValue] = color?.rawValue ?? "" }
    @ObservationIgnored var inboxFrame: CGRect = .zero
    /// Board, dessen Name gerade in der Seitenleiste bearbeitet wird (S-001, S-002).
    var renamingBoard: UUID?
    /// Board, für das die Rückfrage „löschen?“ offen ist (S-003).
    var boardToDelete: UUID?
    /// Zoomstufe der Fläche in Prozent, für die Symbolleiste.
    var zoomPercent = 100
    /// Offenes Sheet „Neuer Link“ / „Link bearbeiten“ (S-018, S-019).
    var linkSheet: LinkSheetRequest?
    /// Kurzer Hinweis unten auf der Fläche, z. B. „Diese Datei ist kein unterstütztes Bild.“
    var notice: String?
    /// Datei, die der Hinweis mit „Im Finder zeigen“ anbietet (z. B. die gespeicherte Sicherung).
    var noticeReveal: URL?
    /// Laufende Arbeit, die länger dauert, z. B. „Sicherung wird erstellt …“ (S-027).
    var busy: String?
    @ObservationIgnored var busyToken: UUID?
    /// Offenes Sheet „Sicherung importieren“ und sein Fortschritt (S-028).
    var importRequest: ImportRequest?
    var importPhase: ImportPhase?
    /// Sheet „Papierkorb“ offen (S-055); steigt bei jeder Änderung am Papierkorb.
    var trashOpen = false
    /// Sheet „Neues Board aus Vorlage“ (S-069); steigt, wenn eigene Vorlagen dazukommen oder gehen.
    var templatesOpen = false
    var templatesVersion = 0
    var trashVersion = 0
    /// Zählt Änderungen am Board-Hintergrund (S-058), damit der Informationsbereich neu zeichnet.
    var backgroundVersion = 0
    /// Automatische Sicherung (S-056): Stand für die Einstellungen.
    var autoBackupStatus: String?
    var autoBackupRunning = false
    var autoBackupSettingsVersion = 0
    @ObservationIgnored var autoBackupTimer: Timer?
    /// Öffnet das Einstellungsfenster (gesetzt von ContentView, für Snapshots und Hinweise).
    @ObservationIgnored var openSettingsWindow: (() -> Void)?
    @ObservationIgnored var importCancelled = false

    /// Der Bilder-Ordner neben der Datenbank (S-015).
    @ObservationIgnored let images = ImageStore(directory: Store.imagesURL)
    @ObservationIgnored let audio = AudioStore(directory: Store.audioURL)
    /// Spielt Audiokarten und steuert Spotify (S-048, S-049).
    @ObservationIgnored let player = MediaPlayer()

    @ObservationIgnored weak var canvas: BoardCanvasView?
    @ObservationIgnored private lazy var saver = Debouncer(delay: .milliseconds(500)) { [weak self] in self?.saveNow() }
    @ObservationIgnored private(set) var lastSaveError: String?

    /// Für AppDelegate (Speichern beim Beenden).
    static weak var current: AppModel?

    init(container: ModelContainer) {
        self.container = container
        Self.current = self
        MenuState.shared.update(inspectorOpen: inspectorOpen)
        player.onNotice = { [weak self] text in self?.showNotice(text) }
        player.onSpotifyInfo = { [weak self] id, artist, duration in
            guard let self, let card = CardHistory.card(id, in: self.container.mainContext) else { return }
            guard card.artist != artist || abs(card.duration - duration) > 0.5 else { return }
            card.artist = artist
            card.duration = duration
            self.scheduleSave()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willResignActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushSave() }
        }
    }

    private var context: ModelContext { container.mainContext }

    // MARK: Speichern (S-013)

    /// Nach jeder Änderung: speichert 0,5 s nach der letzten Änderung.
    func scheduleSave() { saver.schedule() }

    /// Mitteilungen zu fälligen Aufgaben (S-051). Testläufe planen nur zum Schein.
    @ObservationIgnored lazy var reminders: Reminders = {
        let reminders = Reminders(center: Store.isOverridden ? RecordingReminderCenter() : SystemReminderCenter())
        reminders.onDenied = { [weak self] in
            self?.showNotice("Mitteilungen für Pinnwerk sind aus. Erlaube sie in den Systemeinstellungen unter Mitteilungen.")
        }
        return reminders
    }()

    func syncReminders() { reminders.sync(context) }

    /// Karte, die nach dem Öffnen ihres Boards ausgewählt und gezeigt werden soll.
    @ObservationIgnored var pendingReveal: UUID?

    /// Board einer Karte öffnen und die Karte zeigen (Klick auf eine Erinnerung).
    func revealCard(_ id: UUID) {
        guard let card = CardHistory.card(id, in: context), let board = card.board else { return }
        if card.inInbox { inboxOpen = true }
        pendingReveal = id
        if selectedBoard == board.uid { canvas?.applyPendingReveal() } else { selectedBoard = board.uid }
        NSApp.activate()
    }

    /// Sofort speichern, beim Beenden und beim Wechsel in eine andere App.
    func flushSave() {
        canvas?.endEditingForSave()
        saver.flush()
        if context.hasChanges { saveNow() }
    }

    func saveNow() {
        do {
            try context.save()
            lastSaveError = nil
            reminders.sync(context)
        } catch {
            lastSaveError = error.localizedDescription
            print("Speichern fehlgeschlagen: \(error)")
            saver.schedule()  // erneut versuchen
        }
    }

    // MARK: Boards

    func boards() -> [Board] {
        (try? context.fetch(FetchDescriptor<Board>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    /// Boards oben in der Seitenleiste, ohne Unterboards.
    func topBoards() -> [Board] { boards().filter { !$0.isNested } }

    func children(of board: Board) -> [Board] { BoardTree.children(of: board, in: context) }

    /// Alle erreichbaren Boards als Baum, mit Tiefe (für „Verschieben nach“).
    func boardOutline() -> [(Board, Int)] {
        var result: [(Board, Int)] = []
        var seen: Set<UUID> = []
        func walk(_ board: Board, _ depth: Int) {
            guard seen.insert(board.uid).inserted else { return }
            result.append((board, depth))
            for child in children(of: board) { walk(child, depth + 1) }
        }
        for board in topBoards() { walk(board, 0) }
        return result
    }

    /// Weg von oben bis zum Board (für die Pfadleiste).
    func path(to board: Board) -> [Board] { BoardTree.path(to: board, in: context) }

    /// Ein Board öffnen (Doppelklick auf eine Board-Karte, Pfadleiste, Seitenleiste).
    func open(_ uid: UUID) {
        guard board(uid) != nil else { return }
        selectedBoard = uid
    }

    /// ⌘↑: zum übergeordneten Board.
    func openParent() {
        guard let current = board(selectedBoard), let parent = BoardTree.parent(of: current, in: context) else { return }
        selectedBoard = parent.uid
    }

    /// Die Seitenleiste klappt die Boards über dem gewählten auf.
    private func revealInSidebar(_ uid: UUID?) {
        guard let board = board(uid) else { return }
        let ancestors = path(to: board).dropLast().map(\.uid)
        if !Set(ancestors).isSubset(of: expandedBoards) { expandedBoards.formUnion(ancestors) }
        MenuState.shared.update(canGoUp: ancestors.count > 0)
    }

    /// Beim Start: Unterboards, deren Board-Karte gelöscht wurde, samt Inhalt entfernen.
    /// Bis dahin bleiben sie, damit ⌘Z sie zurückholen kann.
    /// Beim Start: verwaiste Unterboards (S-032) und hängende Pfeile (S-041) aufräumen.
    func removeOrphanBoards() {
        let removed = BoardTree.removeOrphans(in: context) + ArrowGeometry.removeDangling(in: context)
        if removed > 0 { scheduleSave() }
    }

    func board(_ uid: UUID?) -> Board? {
        guard let uid else { return nil }
        return boards().first { $0.uid == uid }
    }

    /// S-001: legt „Neues Board“ (oder „Neues Board 2“ …) am Ende an, wählt es aus
    /// und markiert den Namen zum Umbenennen.
    @discardableResult
    func addBoard(rename: Bool = true) -> Board {
        let existing = topBoards()
        let board = Board(name: BoardName.nextDefault(existing: existing.map(\.name)),
                          sortIndex: (existing.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(board)
        saveNow()
        selectedBoard = board.uid
        if rename { renamingBoard = board.uid }
        return board
    }

    /// S-002: Ein leerer Name wird abgelehnt, das Board behält den alten Namen.
    @discardableResult
    func rename(_ uid: UUID, to text: String) -> Bool {
        defer { renamingBoard = nil }
        guard let board = board(uid), let name = BoardName.clean(text) else { return false }
        if board.name != name {
            board.name = name
            scheduleSave()
        }
        return true
    }

    /// S-043: Farbe eines Boards (nil: automatisch). Board-Karten zeigen sie sofort.
    func setColor(_ color: CardColor?, of board: Board) {
        let raw = color?.rawValue ?? ""
        guard board.color != raw else { return }
        board.color = raw
        scheduleSave()
        canvas?.reloadCards()
    }

    /// S-043: Symbol eines Boards.
    func setSymbol(_ symbol: String, of board: Board) {
        let raw = symbol == BoardSymbol.standard ? "" : symbol
        guard board.symbol != raw else { return }
        board.symbol = raw
        scheduleSave()
        canvas?.reloadCards()
    }

    /// S-003: Rückfrage anzeigen.
    func askToDelete(_ uid: UUID?) {
        guard let uid, let board = board(uid) else { return }
        if board.isNested {
            showNotice("Ein Unterboard löschst du über seine Karte auf dem Board darüber.")
            return
        }
        boardToDelete = uid
    }

    /// S-003: löscht das Board samt Karten und Unterboards und wählt das Board darüber aus.
    func deleteBoard(_ board: Board) {
        let list = topBoards()
        let index = list.firstIndex { $0.uid == board.uid } ?? 0
        // S-054: Erst in den Papierkorb, dann löschen.
        Trash.add(board: board, in: context)
        trashVersion += 1
        for sub in BoardTree.descendants(of: board, in: context) { context.delete(sub) }
        context.delete(board)
        saveNow()
        let rest = topBoards()
        selectedBoard = rest.isEmpty ? nil : rest[max(0, min(index - 1, rest.count - 1))].uid
    }

    /// S-004: neue Reihenfolge aus der Seitenleiste übernehmen.
    func moveBoards(from source: IndexSet, to destination: Int) {
        for (index, board) in BoardOrder.moved(topBoards(), from: source, to: destination).enumerated()
        where board.sortIndex != index {
            board.sortIndex = index
        }
        scheduleSave()
    }
}

/// Spiegel für die Menüleiste: SwiftUI-Menüs beobachten @Observable nicht zuverlässig
/// (siehe bama:swift-swiftui, „Menu commands“).
final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published private(set) var hasBoard = false
    /// Genau eine Linkkarte ist ausgewählt (für „Im Browser öffnen“ ⌘O).
    @Published private(set) var selectedLink = false
    func update(hasBoard: Bool) { if self.hasBoard != hasBoard { self.hasBoard = hasBoard } }
    func update(selectedLink: Bool) { if self.selectedLink != selectedLink { self.selectedLink = selectedLink } }
    /// Mindestens eine Karte ist ausgewählt (für Duplizieren ⌘D).
    @Published private(set) var hasSelection = false
    func update(hasSelection: Bool) { if self.hasSelection != hasSelection { self.hasSelection = hasSelection } }
    /// Alle ausgewählten Karten sind fixiert (Menü „Fixierung lösen“ statt „Position fixieren“).
    @Published private(set) var selectionLocked = false
    func update(selectionLocked: Bool) { if self.selectionLocked != selectionLocked { self.selectionLocked = selectionLocked } }
    /// Das gezeigte Board ist ein Unterboard (Menü „Übergeordnetes Board“).
    @Published private(set) var canGoUp = false
    func update(canGoUp: Bool) { if self.canGoUp != canGoUp { self.canGoUp = canGoUp } }
    /// Werkzeug „Pfeil“ ist an (Häkchen bei „Pfeile ziehen“).
    @Published private(set) var arrowMode = false
    func update(arrowMode: Bool) { if self.arrowMode != arrowMode { self.arrowMode = arrowMode } }
    /// Werkzeug „Stift“ ist an (Häkchen bei „Zeichnen“).
    @Published private(set) var drawMode = false
    func update(drawMode: Bool) { if self.drawMode != drawMode { self.drawMode = drawMode } }
    @Published private(set) var mindmapMode = false
    func update(mindmapMode: Bool) { if self.mindmapMode != mindmapMode { self.mindmapMode = mindmapMode } }
    @Published private(set) var inspectorOpen = false
    func update(inspectorOpen: Bool) { if self.inspectorOpen != inspectorOpen { self.inspectorOpen = inspectorOpen } }
}

/// Was das Link-Sheet zeigt: einen neuen Link (an `point` oder in der Mitte) oder eine
/// bestehende Linkkarte (`editing`).
struct LinkSheetRequest: Identifiable {
    let id = UUID()
    var editing: UUID?
    var address = ""
    var title = ""
    var point: CGPoint?

    init(editing: UUID? = nil, address: String = "", title: String = "", point: CGPoint? = nil) {
        self.editing = editing
        self.address = address
        self.title = title
        self.point = point
    }
}

extension AppModel {
    func showNotice(_ text: String, reveal: URL? = nil) {
        noticeReveal = reveal
        notice = text
        if let canvas { canvas.announce(text) }
    }

    /// Sheet „Neuer Link“: übernimmt die Adresse aus der Zwischenablage, wenn dort eine liegt.
    func askForNewLink() {
        guard canvas?.board != nil else { return }
        let clip = NSPasteboard.general.string(forType: .string).flatMap { LinkAddress.strict($0) }
        linkSheet = LinkSheetRequest(address: clip?.absoluteString ?? "")
    }

    /// Ergebnis des Link-Sheets übernehmen.
    func finishLinkSheet(_ request: LinkSheetRequest, url: URL, title: String) {
        if let id = request.editing {
            canvas?.updateLink(id, url: url, title: title)
        } else if let point = request.point {
            canvas?.createLinkCard(url: url, title: title, at: CGPoint(x: point.x - 20, y: point.y - 18))
        } else {
            canvas?.createLinkCard(url: url, title: title)
        }
        linkSheet = nil
    }

    /// Bilder und Audiodateien, auf die weder eine Karte noch ein Eintrag im Papierkorb von Pinnwerk
    /// zeigt, kommen beim Start in den Papierkorb des Macs. Von dort lassen sie sich zurückholen.
    /// Läuft nur, wenn die Datenbank sicher gelesen wurde.
    func moveUnusedImagesToTrash() {
        removeOrphanBoards()
        guard let cards = try? container.mainContext.fetch(FetchDescriptor<Card>()) else { return }
        // Einträge im Papierkorb (S-054) zählen mit: Ihre Dateien bleiben, bis sie ablaufen.
        let inTrash = Trash.referencedFiles(in: container.mainContext)
        // Hintergrundbilder der Boards (S-058) sind auch in Gebrauch.
        let backgrounds = ((try? container.mainContext.fetch(FetchDescriptor<Board>())) ?? []).map(\.backgroundImage)
        let referenced = Set((cards.map(\.imageFile) + backgrounds).filter { !$0.isEmpty }).union(inTrash.images)
        let referencedAudio = Set(cards.map(\.mediaFile).filter { !$0.isEmpty }).union(inTrash.audio)
        for url in images.orphans(referenced: referenced) + audio.orphans(referenced: referencedAudio) {
            // Testläufe in /tmp räumen direkt weg, damit der Papierkorb nicht mit Testbildern volläuft.
            if Store.isOverridden {
                try? FileManager.default.removeItem(at: url)
            } else {
                try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }
}

extension BoardCanvasView {
    /// Beim Speichern vor dem Beenden: offene Bearbeitung übernehmen, Ausschnitt merken.
    func endEditingForSave() {
        endEditing()
    }
}
