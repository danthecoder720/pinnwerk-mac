import CoreGraphics
import Foundation
import SwiftData

// Vorlagen (S-069, S-070): fertige Boards zum Loslegen und eigene Boards als Vorlage.
// Eingebaute Vorlagen entstehen hier im Code; eigene liegen als `.pinnwerk-vorlage` im
// Ordner „Vorlagen“ und haben dasselbe Format wie eine Sicherung mit einem Board.

public enum BoardTemplate: String, CaseIterable, Sendable, Identifiable {
    case travel, week, moodboard, project, mindmap

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .travel: "Reiseplanung"
        case .week: "Wochenplan"
        case .moodboard: "Moodboard"
        case .project: "Projekt"
        case .mindmap: "Mindmap"
        }
    }

    public var summary: String {
        switch self {
        case .travel: "Packliste, Reiseverlauf, Budget und Ideen"
        case .week: "Sieben Tage als Spalten, dazu Aufgaben und Notizen"
        case .moodboard: "Farben, Formen und Stichworte für eine Stimmung"
        case .project: "Kanban, Meilensteine und nächste Schritte"
        case .mindmap: "Ein Thema in der Mitte, Gedanken als Äste"
        }
    }

    public var symbol: String {
        switch self {
        case .travel: "airplane"
        case .week: "calendar"
        case .moodboard: "paintpalette"
        case .project: "folder"
        case .mindmap: "point.3.connected.trianglepath.dotted"
        }
    }

    /// Legt das Board mit allen Karten an. Gespeichert wird nicht; das macht der Aufrufer.
    @discardableResult
    public func insert(into context: ModelContext, sortIndex: Int, now: Date = .now, calendar: Calendar = .current) -> Board {
        let board = Board(name: title, sortIndex: sortIndex)
        board.symbol = symbol
        context.insert(board)
        var z = 0
        @discardableResult
        func add(_ kind: CardKind, _ x: Double, _ y: Double, _ w: Double, _ h: Double, text: String = "",
                 color: CardColor? = nil, _ setup: (Card) -> Void = { _ in }) -> Card {
            let card = Card(kind: kind, x: x, y: y, width: w, height: h)
            card.text = text
            card.color = color?.rawValue ?? ""
            card.zIndex = kind == .frame ? -100 + z : z
            z += 1
            setup(card)
            context.insert(card)
            card.board = board
            return card
        }
        func tasks(_ texts: [String], done: Int = 0) -> Data {
            TaskList.encode(texts.enumerated().map { TaskItem(text: $0.element, done: $0.offset < done) })
        }
        // Datumsangaben relativ zu heute, damit der Zeitstrahl nie in der Vergangenheit beginnt.
        func day(_ offset: Int) -> String {
            let d = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            let c = calendar.dateComponents([.day, .month, .year], from: d)
            return "\(c.day!).\(c.month!).\(c.year!)"
        }
        switch self {
        case .travel:
            board.color = CardColor.sky.rawValue
            add(.frame, 0, 0, 312, 296, text: "Vorbereitung", color: .sky)
            add(.tasks, 36, 52, TaskLayout.width, TaskLayout.height(count: 5)) {
                $0.items = tasks(["Reisepass prüfen", "Unterkunft buchen", "Ladekabel", "Sonnencreme", "Reiseapotheke"], done: 1)
            }
            add(.timeline, 360, 0, 520, 180, text: "\(day(14)) Abfahrt\n\(day(16)) Stadtführung\n\(day(19)) Wanderung\n\(day(24)) Rückreise")
            add(.table, 360, 212, 300, TableLayout.height(rows: 4, sums: true),
                text: "Was\tBetrag\nUnterkunft\t480 €\nAnreise\t120 €\nEssen\t250 €")
            add(.text, 692, 212, 188, 112, text: "Ideen für Ausflüge:\nAltstadt, Markt, Badesee", color: .sand)
            add(.text, 692, 340, 188, 64, text: "Wichtige Adressen", color: .sage)
        case .week:
            board.color = CardColor.sage.rawValue
            let week = KanbanBoard(lanes: ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"].map {
                KanbanBoard.Lane(title: $0)
            })
            var plan = week
            plan.lanes[0].items = ["Wochenplanung"]
            plan.lanes[2].items = ["Sport"]
            plan.lanes[4].items = ["Einkaufen"]
            plan.lanes[5].items = ["Freunde treffen"]
            let size = KanbanLayout.size(for: plan)
            add(.kanban, 0, 0, size.width, size.height, text: plan.text)
            add(.tasks, 0, size.height + 32, TaskLayout.width, TaskLayout.height(count: 3)) {
                $0.items = tasks(["Rechnungen bezahlen", "Arzttermin vereinbaren", "Geburtstagsgeschenk"])
            }
            add(.text, TaskLayout.width + 32, size.height + 32, 220, 96, text: "Notizen zur Woche", color: .sand)
        case .moodboard:
            board.background = BoardPattern.plain.rawValue
            board.color = CardColor.rose.rawValue
            add(.text, 0, 0, 260, 64, text: "Stimmung: warm, ruhig, natürlich")
            for (i, hex) in ["#E9C46A", "#F4A261", "#E76F51", "#2A9D8F"].enumerated() {
                add(.swatch, Double(i) * 140, 96, 120, 120) { $0.swatch = hex }
            }
            add(.shape, 0, 248, 200, 120, text: "Holz und Leinen", color: .sand) { $0.shape = ShapeKind.cloud.rawValue }
            add(.shape, 232, 248, 160, 160, text: "Licht", color: .sky) { $0.shape = ShapeKind.circle.rawValue }
            add(.sticker, 424, 264, 96, 96, text: "🌿")
            add(.sticker, 440, 368, 96, 96, text: "☕️")
            add(.text, 0, 400, 200, 96, text: "Bilder hierher ziehen", color: .lavender)
        case .project:
            board.color = CardColor.lavender.rawValue
            var plan = KanbanBoard.parse(KanbanBoard.standard)
            plan.lanes[0].items = ["Ideen sammeln", "Entwurf"]
            plan.lanes[1].items = ["Umsetzung"]
            plan.lanes[2].items = ["Start festlegen"]
            let size = KanbanLayout.size(for: plan)
            add(.text, 0, 0, size.width, 64, text: "Ziel: Was soll am Ende fertig sein?", color: .sand)
            add(.kanban, 0, 96, size.width, size.height, text: plan.text)
            add(.timeline, size.width + 32, 96, 480, 180, text: "\(day(7)) Entwurf fertig\n\(day(21)) Erste Version\n\(day(42)) Abschluss")
            add(.tasks, size.width + 32, 308, TaskLayout.width, TaskLayout.height(count: 3)) {
                $0.items = tasks(["Beteiligte einladen", "Termine festlegen", "Material besorgen"])
            }
        case .mindmap:
            board.color = CardColor.coral.rawValue
            let root = add(.text, 0, 0, Mindmap.nodeSize.width, Mindmap.nodeSize.height, text: "Thema", color: .sky)
            var children: [UUID: [UUID]] = [:]
            var sizes: [UUID: CGSize] = [root.uid: Mindmap.nodeSize]
            var nodes: [UUID: Card] = [root.uid: root]
            for (i, text) in ["Erster Gedanke", "Zweiter Gedanke", "Dritter Gedanke"].enumerated() {
                let node = add(.text, 0, Double(i) * 80, Mindmap.nodeSize.width, Mindmap.nodeSize.height, text: text, color: .sky)
                children[root.uid, default: []].append(node.uid)
                sizes[node.uid] = Mindmap.nodeSize
                nodes[node.uid] = node
                let arrow = add(.arrow, 0, 0, 1, 1, color: .sky)
                arrow.fromCard = root.uid
                arrow.toCard = node.uid
            }
            let layout = Mindmap.layout(root: root.uid, at: CGRect(x: 0, y: 0, width: Mindmap.nodeSize.width, height: Mindmap.nodeSize.height),
                                        children: children, sizes: sizes)
            for (id, r) in layout {
                nodes[id]?.x = r.minX
                nodes[id]?.y = r.minY
            }
        }
        // Ausschnitt so, dass die Karten zu sehen sind.
        let rects = board.cards.filter { $0.kind != .arrow }.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        if let first = rects.first {
            let all = rects.dropFirst().reduce(first) { $0.union($1) }
            board.viewportX = all.midX
            board.viewportY = all.midY
            // Passend für ein kleines Fenster neben der Werkzeugleiste (etwa 720 × 560 Punkte frei), in 5-%-Schritten.
            let fit = min(1, 720 / max(all.width, 1), 560 / max(all.height, 1))
            board.zoom = max(0.4, (fit * 20).rounded(.down) / 20)
        }
        return board
    }
}

/// Eigene Vorlagen (S-070) als Dateien.
public enum TemplateFile {
    public static let fileExtension = "pinnwerk-vorlage"

    /// Das Board mit seinen Unterboards. Das Board selbst liegt oben, ohne Ausschnitt-Merkmale fremder Boards.
    public static func manifest(for board: Board, in context: ModelContext, now: Date = .now) -> Backup.Manifest {
        var top = Backup.BoardRecord(board)
        top.isNested = false
        top.sortIndex = 0
        let nested = BoardTree.descendants(of: board, in: context).enumerated().map { i, b in
            var r = Backup.BoardRecord(b)
            r.sortIndex = i + 1
            return r
        }
        // Verknüpfungen auf Boards außerhalb der Vorlage würden ins Leere zeigen: die bleiben weg.
        let inside = Set([board.uid] + nested.map(\.uid))
        func clean(_ r: Backup.BoardRecord) -> Backup.BoardRecord {
            var r = r
            r.cards = r.cards.filter { $0.kind != .shortcut || $0.refBoard.map(inside.contains) == true }
            r.cards = r.cards.map { var c = $0; c.inInbox = false; return c }
            return r
        }
        return Backup.Manifest(format: Backup.formatName, version: Backup.formatVersion, createdAt: now,
                               boards: [clean(top)] + nested.map(clean))
    }

    /// Dateiname ohne Zeichen, die der Finder nicht mag.
    public static func fileName(for name: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? "Vorlage" : String(cleaned.prefix(80))) + "." + fileExtension
    }

    /// Die Vorlagen im Ordner, nach Namen sortiert.
    public static func list(in folder: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == fileExtension }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    public static func displayName(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }
}
