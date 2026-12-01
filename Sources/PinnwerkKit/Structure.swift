import CoreGraphics
import Foundation

// Ordnen und Strukturieren (S-062 bis S-069): Einfügen mit Verstand, Anordnen, Hilfslinien,
// Mindmap, Rahmen, Tabelle, Zeitstrahl, Kanban. Nur Daten und Geometrie, gezeichnet wird in der App.
// Tabelle, Zeitstrahl und Kanban speichern ihren Inhalt als Text in `card.text` (eine Zeile pro
// Zeile/Eintrag), damit Kopieren, Sicherung und Papierkorb ohne neues Datenbankfeld auskommen.

// MARK: Einfügen mit Verstand (S-062)

public enum SmartPaste {
    public struct ListLine: Equatable, Sendable {
        public var text: String
        public var done: Bool
        public init(text: String, done: Bool = false) {
            self.text = text
            self.done = done
        }
    }

    public enum Result: Equatable, Sendable {
        /// Eine gewöhnliche Textkarte.
        case text
        /// Eine Aufgabenliste.
        case list([ListLine])
        /// Mehrere Linkkarten (eine Adresse pro Zeile).
        case links([URL])
        /// Eine Tabellenkarte (Text im Tabellenformat).
        case table(String)
    }

    private static let bullets = ["- ", "* ", "• ", "– ", "— ", "· ", "▪ ", "◦ "]

    /// Was aus eingefügtem Text werden soll.
    public static func classify(_ text: String) -> Result {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return .text }
        // Mehrere Adressen, eine pro Zeile.
        let urls = lines.compactMap(LinkAddress.strict)
        if urls.count == lines.count, urls.count <= 20 { return .links(urls) }
        // Zeilen mit Tabulatoren (aus Numbers, Excel, einer Webseite): eine Tabelle.
        let tabbed = lines.filter { $0.contains("\t") }
        if tabbed.count >= 2, tabbed.count * 2 >= lines.count {
            return .table(TableData.parse(text).text)
        }
        // Eine Liste: Aufzählungszeichen, Kästchen oder Nummern, oder lauter kurze Zeilen.
        var marked = 0
        let items = lines.map { line -> ListLine in
            let (clean, done, hadMarker) = stripMarker(line)
            if hadMarker { marked += 1 }
            return ListLine(text: clean, done: done)
        }
        guard lines.count <= 200 else { return .text }
        if marked * 2 >= lines.count { return .list(items.filter { !$0.text.isEmpty }) }
        let short = lines.allSatisfy { $0.count <= 60 }
        let sentences = lines.filter { $0.hasSuffix(".") || $0.hasSuffix(":") || $0.hasSuffix(",") }.count
        if short, sentences * 3 < lines.count { return .list(items) }
        return .text
    }

    /// Entfernt Aufzählungszeichen, Kästchen und Nummern am Zeilenanfang.
    static func stripMarker(_ line: String) -> (String, Bool, Bool) {
        var s = line
        var done = false
        var marker = false
        for b in bullets where s.hasPrefix(b) {
            s = String(s.dropFirst(b.count))
            marker = true
            break
        }
        let boxes: [(String, Bool)] = [("[ ] ", false), ("[x] ", true), ("[X] ", true), ("☐ ", false), ("☑ ", true), ("✓ ", true), ("✔ ", true), ("✅ ", true)]
        for (box, isDone) in boxes where s.hasPrefix(box) {
            s = String(s.dropFirst(box.count))
            done = isDone
            marker = true
            break
        }
        if !marker, let match = s.firstMatch(of: /^\d{1,3}[.)]\s+/) {
            s = String(s[match.range.upperBound...])
            marker = true
        }
        return (s.trimmingCharacters(in: .whitespaces), done, marker)
    }
}

// MARK: Automatisch anordnen (S-063)

public enum Arrange {
    public enum Mode: String, CaseIterable, Sendable {
        case grid, row, stack, alignLeft, alignTop, distributeHorizontally, distributeVertically

        public var title: String {
            switch self {
            case .grid: "Als Raster"
            case .row: "In einer Reihe"
            case .stack: "Untereinander"
            case .alignLeft: "Links ausrichten"
            case .alignTop: "Oben ausrichten"
            case .distributeHorizontally: "Waagerecht verteilen"
            case .distributeVertically: "Senkrecht verteilen"
            }
        }

        /// Verteilen braucht mindestens drei Karten, alles andere zwei.
        public var minimumCount: Int {
            self == .distributeHorizontally || self == .distributeVertically ? 3 : 2
        }
    }

    public static let gap = 24.0

    /// Neue Rechtecke für die Karten. Die linke obere Ecke der Auswahl bleibt, wo sie war.
    public static func layout(_ items: [CardGeometry.Item], mode: Mode, gap: Double = gap) -> [UUID: CGRect] {
        guard items.count >= mode.minimumCount else { return [:] }
        let bounds = items.dropFirst().reduce(items[0].rect) { $0.union($1.rect) }
        var result: [UUID: CGRect] = [:]
        switch mode {
        case .grid:
            let ordered = CardGeometry.readingOrder(items).compactMap { id in items.first { $0.id == id } }
            let columns = Int(ceil(Double(ordered.count).squareRoot()))
            let cellWidth = ordered.map(\.rect.width).max() ?? 0
            var y = bounds.minY
            for start in stride(from: 0, to: ordered.count, by: columns) {
                let row = ordered[start..<min(start + columns, ordered.count)]
                for (i, item) in row.enumerated() {
                    result[item.id] = CGRect(x: bounds.minX + Double(i) * (cellWidth + gap), y: y,
                                             width: item.rect.width, height: item.rect.height)
                }
                y += (row.map(\.rect.height).max() ?? 0) + gap
            }
        case .row:
            var x = bounds.minX
            for item in items.sorted(by: { ($0.rect.minX, $0.rect.minY) < ($1.rect.minX, $1.rect.minY) }) {
                result[item.id] = CGRect(x: x, y: bounds.minY, width: item.rect.width, height: item.rect.height)
                x += item.rect.width + gap
            }
        case .stack:
            var y = bounds.minY
            for item in items.sorted(by: { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }) {
                result[item.id] = CGRect(x: bounds.minX, y: y, width: item.rect.width, height: item.rect.height)
                y += item.rect.height + gap
            }
        case .alignLeft:
            for item in items { result[item.id] = CGRect(origin: CGPoint(x: bounds.minX, y: item.rect.minY), size: item.rect.size) }
        case .alignTop:
            for item in items { result[item.id] = CGRect(origin: CGPoint(x: item.rect.minX, y: bounds.minY), size: item.rect.size) }
        case .distributeHorizontally:
            let sorted = items.sorted { $0.rect.minX < $1.rect.minX }
            let total = sorted.reduce(0) { $0 + $1.rect.width }
            let space = (bounds.width - total) / Double(sorted.count - 1)
            var x = bounds.minX
            for item in sorted {
                result[item.id] = CGRect(origin: CGPoint(x: x, y: item.rect.minY), size: item.rect.size)
                x += item.rect.width + space
            }
        case .distributeVertically:
            let sorted = items.sorted { $0.rect.minY < $1.rect.minY }
            let total = sorted.reduce(0) { $0 + $1.rect.height }
            let space = (bounds.height - total) / Double(sorted.count - 1)
            var y = bounds.minY
            for item in sorted {
                result[item.id] = CGRect(origin: CGPoint(x: item.rect.minX, y: y), size: item.rect.size)
                y += item.rect.height + space
            }
        }
        return result
    }
}

// MARK: Hilfslinien beim Ziehen (S-063)

public enum Snap {
    /// Eine Hilfslinie: senkrecht bei x = `position` (von `from` bis `to` in y) oder waagerecht.
    public struct Guide: Equatable, Sendable {
        public var vertical: Bool
        public var position: Double
        public var from: Double
        public var to: Double
    }

    public struct Result: Equatable, Sendable {
        public var dx: Double
        public var dy: Double
        public var guides: [Guide]
    }

    /// Wie weit `moving` rücken muss, damit eine Kante oder Mitte an einer anderen Karte liegt.
    /// Nur innerhalb von `threshold` (in Flächenpunkten).
    public static func snap(_ moving: CGRect, to others: [CGRect], threshold: Double) -> Result {
        func best(_ mine: [Double], _ theirs: [(Double, CGRect)]) -> (Double, Double, [CGRect])? {
            var found: (Double, Double, [CGRect])?
            for m in mine {
                for (t, rect) in theirs {
                    let d = t - m
                    guard abs(d) <= threshold else { continue }
                    if let f = found, abs(f.0) < abs(d) - 0.01 { continue }
                    if let f = found, abs(abs(f.0) - abs(d)) <= 0.01, f.1 == t {
                        found = (f.0, t, f.2 + [rect])
                    } else {
                        found = (d, t, [rect])
                    }
                }
            }
            return found
        }
        let xs: [(Double, CGRect)] = others.flatMap { r in [(Double(r.minX), r), (Double(r.midX), r), (Double(r.maxX), r)] }
        let ys: [(Double, CGRect)] = others.flatMap { r in [(Double(r.minY), r), (Double(r.midY), r), (Double(r.maxY), r)] }
        let bx = best([moving.minX, moving.midX, moving.maxX], xs)
        let by = best([moving.minY, moving.midY, moving.maxY], ys)
        let dx = bx?.0 ?? 0, dy = by?.0 ?? 0
        let moved = moving.offsetBy(dx: dx, dy: dy)
        var guides: [Guide] = []
        if let bx {
            let span = bx.2.reduce(moved) { $0.union($1) }
            guides.append(Guide(vertical: true, position: bx.1, from: span.minY, to: span.maxY))
        }
        if let by {
            let span = by.2.reduce(moved) { $0.union($1) }
            guides.append(Guide(vertical: false, position: by.1, from: span.minX, to: span.maxX))
        }
        return Result(dx: dx, dy: dy, guides: guides)
    }
}

// MARK: Mindmap (S-064)

public enum Mindmap {
    public static let horizontalGap = 72.0
    public static let verticalGap = 20.0
    public static let nodeSize = CGSize(width: 180, height: 56)

    /// Kinder je Karte aus den Pfeilen (von → zu). Jede Karte hat höchstens einen Elternteil:
    /// der erste Pfeil, der auf sie zeigt. `order` legt die Reihenfolge fest (z. B. nach y).
    public static func children(arrows: [(from: UUID, to: UUID)], order: (UUID, UUID) -> Bool) -> [UUID: [UUID]] {
        var parent: [UUID: UUID] = [:]
        for a in arrows where a.from != a.to && parent[a.to] == nil { parent[a.to] = a.from }
        var result: [UUID: [UUID]] = [:]
        for (child, p) in parent { result[p, default: []].append(child) }
        for key in result.keys { result[key]?.sort(by: order) }
        return result
    }

    /// Die Wurzel eines Baums: so lange zum Elternteil, bis keiner mehr da ist (Kreise enden).
    public static func root(of id: UUID, children: [UUID: [UUID]]) -> UUID {
        var parent: [UUID: UUID] = [:]
        for (p, list) in children { for c in list { parent[c] = p } }
        var current = id
        var seen: Set<UUID> = [id]
        while let p = parent[current], seen.insert(p).inserted { current = p }
        return current
    }

    /// Ordnet den Baum unter `root` an: Kinder rechts vom Elternteil, untereinander, mittig
    /// zum Elternteil. Die Wurzel bleibt, wo sie ist.
    public static func layout(root: UUID, at rootRect: CGRect, children: [UUID: [UUID]], sizes: [UUID: CGSize],
                              horizontalGap: Double = horizontalGap, verticalGap: Double = verticalGap) -> [UUID: CGRect] {
        var heights: [UUID: Double] = [:]
        var visiting: Set<UUID> = []
        func subtree(_ id: UUID) -> Double {
            if let h = heights[id] { return h }
            guard visiting.insert(id).inserted else { return 0 }
            let own = sizes[id]?.height ?? nodeSize.height
            let kids = children[id] ?? []
            let sum = kids.map(subtree).reduce(0, +) + Double(max(kids.count - 1, 0)) * verticalGap
            let h = max(own, sum)
            heights[id] = h
            return h
        }
        _ = subtree(root)
        var result: [UUID: CGRect] = [root: rootRect]
        var placed: Set<UUID> = [root]
        func place(_ id: UUID, rect: CGRect) {
            let kids = (children[id] ?? []).filter { !placed.contains($0) }
            guard !kids.isEmpty else { return }
            let total = kids.map { heights[$0] ?? 0 }.reduce(0, +) + Double(kids.count - 1) * verticalGap
            var y = rect.midY - total / 2
            let x = rect.maxX + horizontalGap
            for kid in kids {
                placed.insert(kid)
                let size = sizes[kid] ?? nodeSize
                let h = heights[kid] ?? size.height
                let r = CGRect(x: x, y: y + (h - size.height) / 2, width: size.width, height: size.height)
                result[kid] = r
                place(kid, rect: r)
                y += h + verticalGap
            }
        }
        place(root, rect: rootRect)
        return result
    }
}

// MARK: Rahmen (S-065)

public enum FrameGeometry {
    /// Höhe der Titelzeile; dort und am Rand fasst man den Rahmen an.
    public static let titleHeight = 36.0
    public static let edge = 8.0
    public static let padding = 32.0
    public static let minSize = CGSize(width: 200, height: 140)

    /// Karten, die ganz im Rahmen liegen, gehen beim Ziehen mit.
    public static func members(of frame: CGRect, in items: [CardGeometry.Item], excluding: Set<UUID>) -> [UUID] {
        items.filter { !excluding.contains($0.id) && frame.contains($0.rect) }.map(\.id)
    }

    /// Fasst der Punkt den Rahmen an (Titelzeile oder Rand)? Innen zieht man einen Auswahlrahmen auf.
    public static func grabs(_ p: CGPoint, frame r: CGRect, zoom: Double) -> Bool {
        guard r.contains(p) else { return false }
        if p.y <= r.minY + max(titleHeight, 24 / max(zoom, 0.1)) { return true }
        let e = edge / max(zoom, 0.1)
        return p.x <= r.minX + e || p.x >= r.maxX - e || p.y >= r.maxY - e
    }

    /// Rahmen um eine Auswahl: mit Rand und Platz für den Titel.
    public static func enclosing(_ rects: [CGRect]) -> CGRect {
        guard let first = rects.first else { return CGRect(origin: .zero, size: minSize) }
        let u = rects.dropFirst().reduce(first) { $0.union($1) }
        let r = CGRect(x: u.minX - padding, y: u.minY - padding - titleHeight + 8,
                       width: u.width + 2 * padding, height: u.height + 2 * padding + titleHeight - 8)
        return CGRect(x: r.minX, y: r.minY, width: max(r.width, minSize.width), height: max(r.height, minSize.height))
    }
}

// MARK: Tabelle (S-066)

public struct TableData: Equatable, Sendable {
    /// Erste Zeile: Überschriften.
    public var rows: [[String]]

    public init(rows: [[String]]) { self.rows = rows }

    public static let standard = "Was\tBetrag\nZelt\t120\nKocher\t45"

    public var columns: Int { rows.map(\.count).max() ?? 0 }

    /// Zellen durch Tabulator, sonst durch „|“ oder „;“ getrennt.
    public static func parse(_ text: String) -> TableData {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var rows = lines.map { line -> [String] in
            let separator: Character = line.contains("\t") ? "\t" : line.contains("|") ? "|" : line.contains(";") ? ";" : "\t"
            var cells = line.split(separator: separator, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if separator == "|" {
                // Markdown: „| a | b |“
                if cells.first == "" { cells.removeFirst() }
                if cells.last == "" { cells.removeLast() }
            }
            return cells
        }
        // Markdown-Trennzeile „---|---“ fällt weg; leere Zeilen am Ende auch.
        rows.removeAll { row in !row.isEmpty && row.allSatisfy { $0.allSatisfy { "-: ".contains($0) } && !$0.isEmpty } }
        while let last = rows.last, last.allSatisfy(\.isEmpty) { rows.removeLast() }
        return TableData(rows: rows)
    }

    /// Text zum Speichern und Bearbeiten: Zellen durch Tabulator getrennt.
    public var text: String { rows.map { $0.joined(separator: "\t") }.joined(separator: "\n") }

    public func cell(_ row: Int, _ column: Int) -> String {
        rows.indices.contains(row) && rows[row].indices.contains(column) ? rows[row][column] : ""
    }

    /// Summe je Spalte über alle Zeilen außer der Überschrift, wenn jede gefüllte Zelle eine Zahl ist.
    public var sums: [Double?] {
        guard rows.count >= 2 else { return Array(repeating: nil, count: columns) }
        return (0..<columns).map { c in
            let values = rows.dropFirst().map { $0.indices.contains(c) ? $0[c] : "" }.filter { !$0.isEmpty }
            guard !values.isEmpty else { return nil }
            let numbers = values.compactMap(Self.number)
            return numbers.count == values.count ? numbers.reduce(0, +) : nil
        }
    }

    public var hasSums: Bool { sums.contains { $0 != nil } }

    /// Zahlen wie „1.200,50 €“, „12“, „-3,5“, „12.5“, „€ 30“, „20 %“.
    public static func number(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        for unit in ["€", "EUR", "$", "%", "CHF", "£"] { s = s.replacingOccurrences(of: unit, with: "") }
        s = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        guard !s.isEmpty, s.firstMatch(of: /^[+\-−]?[0-9][0-9.,']*$/) != nil else { return nil }
        s = s.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "'", with: "")
        let comma = s.lastIndex(of: ","), dot = s.lastIndex(of: ".")
        if let comma, let dot {
            // Das hintere Zeichen trennt die Nachkommastellen.
            if comma > dot { s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
            else { s = s.replacingOccurrences(of: ",", with: "") }
        } else if comma != nil {
            let parts = s.split(separator: ",")
            // „1,200“ mit genau drei Ziffern danach und mehreren Gruppen ist ein Tausenderpunkt; sonst Komma.
            s = parts.count > 2 ? s.replacingOccurrences(of: ",", with: "") : s.replacingOccurrences(of: ",", with: ".")
        } else if dot != nil {
            let parts = s.split(separator: ".", omittingEmptySubsequences: false)
            // „1.200“ (deutsch) ist tausend zweihundert, „12.5“ zwölfeinhalb.
            if parts.count > 2 || (parts.count == 2 && parts[1].count == 3) { s = s.replacingOccurrences(of: ".", with: "") }
        }
        return Double(s)
    }

    /// Summe so geschrieben wie die Zahlen der Spalte: deutsch, mit € oder %, wenn sie dort stehen.
    public func formattedSum(_ column: Int) -> String {
        guard sums.indices.contains(column), let value = sums[column] else { return "" }
        let samples = rows.dropFirst().map { $0.indices.contains(column) ? $0[column] : "" }
        let decimals = samples.contains { s in
            let n = s.filter { $0.isNumber || $0 == "," || $0 == "." }
            return n.firstMatch(of: /[.,]\d{1,2}$/) != nil
        } || value.rounded() != value
        let style = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "de_DE"))
            .precision(.fractionLength(decimals ? 2 : 0))
        var text = value.formatted(style)
        if samples.contains(where: { $0.contains("€") || $0.contains("EUR") }) { text += " €" }
        else if samples.contains(where: { $0.contains("%") }) { text += " %" }
        return text
    }
}

public enum TableLayout {
    public static let rowHeight = 28.0
    public static let inset = 12.0
    public static let minWidth = 220.0

    public static func height(rows: Int, sums: Bool) -> Double {
        Double(max(rows, 1) + (sums ? 1 : 0)) * rowHeight + 2 * inset
    }

    /// Breiten der Spalten: nach der längsten Zelle gewichtet, mindestens 48.
    public static func columnWidths(_ table: TableData, width: Double) -> [Double] {
        let n = max(table.columns, 1)
        let inner = max(width - 2 * inset, 1)
        let weights = (0..<n).map { c in
            Double(min(max(table.rows.map { $0.indices.contains(c) ? $0[c].count : 0 }.max() ?? 1, 3), 24))
        }
        let total = weights.reduce(0, +)
        return weights.map { max(48, inner * $0 / total) }.normalized(to: inner)
    }
}

private extension Array where Element == Double {
    func normalized(to total: Double) -> [Double] {
        let sum = reduce(0, +)
        guard sum > 0 else { return self }
        return map { $0 * total / sum }
    }
}

// MARK: Zeitstrahl (S-067)

public struct TimelineEntry: Equatable, Sendable {
    public var date: Date?
    public var label: String
    /// Datum, so wie es auf der Karte steht („12. Juli“).
    public var dateText: String

    public init(date: Date?, label: String, dateText: String) {
        self.date = date
        self.label = label
        self.dateText = dateText
    }
}

public enum Timeline {
    public static let standard = "1.7. Planung\n15.7. Abfahrt\n29.7. Rückreise"

    private static let months = ["januar": 1, "jan": 1, "februar": 2, "feb": 2, "märz": 3, "maerz": 3, "mär": 3, "april": 4, "apr": 4,
                                 "mai": 5, "juni": 6, "jun": 6, "juli": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9,
                                 "sept": 9, "oktober": 10, "okt": 10, "november": 11, "nov": 11, "dezember": 12, "dez": 12]

    /// Eine Zeile pro Eintrag: Datum am Anfang, dann der Text. Ohne Datum bleibt der Eintrag an seiner Stelle.
    public static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> [TimelineEntry] {
        let year = calendar.component(.year, from: now)
        return text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { line in
            if let (date, rest) = leadingDate(line, year: year, calendar: calendar) {
                return TimelineEntry(date: date, label: rest, dateText: dateText(date, calendar: calendar))
            }
            return TimelineEntry(date: nil, label: line, dateText: "")
        }
    }

    static func leadingDate(_ line: String, year: Int, calendar: Calendar) -> (Date, String)? {
        func make(_ d: Int, _ m: Int, _ y: Int?) -> Date? {
            var c = DateComponents()
            c.year = y.map { $0 < 100 ? 2000 + $0 : $0 } ?? year
            c.month = m
            c.day = d
            guard let date = calendar.date(from: c), calendar.component(.day, from: date) == d,
                  calendar.component(.month, from: date) == m else { return nil }
            return date
        }
        func rest(_ s: Substring) -> String {
            s.trimmingCharacters(in: CharacterSet(charactersIn: " :–-—\t"))
        }
        if let m = line.firstMatch(of: /^(\d{4})-(\d{1,2})-(\d{1,2})/), let date = make(Int(m.3)!, Int(m.2)!, Int(m.1)!) {
            return (date, rest(line[m.range.upperBound...]))
        }
        if let m = line.firstMatch(of: /^(\d{1,2})\.(\d{1,2})\.(\d{2,4})?/), let date = make(Int(m.1)!, Int(m.2)!, m.3.flatMap { Int($0) }) {
            return (date, rest(line[m.range.upperBound...]))
        }
        if let m = line.firstMatch(of: /^(\d{1,2})\.?\s+([A-Za-zÄÖÜäöü]+)\.?(\s+(\d{4}))?/),
           let month = months[m.2.lowercased()], let date = make(Int(m.1)!, month, m.4.flatMap { Int($0) }) {
            return (date, rest(line[m.range.upperBound...]))
        }
        return nil
    }

    public static func dateText(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE"), calendar: calendar).day().month(.abbreviated))
    }

    /// Stelle jedes Eintrags auf der Linie (0 bis 1). Mit mindestens zwei verschiedenen Daten nach
    /// Datum, sonst gleichmäßig. Einträge ohne Datum liegen zwischen ihren Nachbarn.
    public static func positions(_ entries: [TimelineEntry]) -> [Double] {
        guard entries.count > 1 else { return entries.map { _ in 0.5 } }
        let even = entries.indices.map { Double($0) / Double(entries.count - 1) }
        let dates = entries.compactMap(\.date)
        guard let first = dates.min(), let last = dates.max(), last > first else { return even }
        let span = last.timeIntervalSince(first)
        var result = entries.map { e in e.date.map { $0.timeIntervalSince(first) / span } }
        // Lücken (ohne Datum) zwischen den Nachbarn verteilen.
        for i in result.indices where result[i] == nil {
            let prev = result[..<i].reversed().compactMap { $0 }.first ?? 0
            var j = i
            while j < result.count, result[j] == nil { j += 1 }
            let next = j < result.count ? result[j]! : 1
            let count = Double(j - i + 1)
            for k in i..<j { result[k] = prev + (next - prev) * Double(k - i + 1) / count }
        }
        // Zu dicht beieinander liegende Punkte etwas auseinanderschieben, damit die Texte lesbar bleiben.
        return result.map { $0 ?? 0 }
    }
}

public enum TimelineLayout {
    public static let size = CGSize(width: 520, height: 180)
    public static let inset = 20.0
}

// MARK: Kanban (S-068)

public struct KanbanBoard: Equatable, Sendable {
    public struct Lane: Equatable, Sendable {
        public var title: String
        public var items: [String]
        public init(title: String, items: [String] = []) {
            self.title = title
            self.items = items
        }
    }

    public var lanes: [Lane]

    public init(lanes: [Lane]) { self.lanes = lanes }

    public static let standard = "# Offen\n# Läuft\n# Fertig"

    /// „# Titel“ beginnt eine Spalte, jede andere Zeile ist ein Eintrag. Einträge vor der ersten
    /// Überschrift kommen in die erste Spalte; ganz ohne Überschriften gelten Offen, Läuft, Fertig.
    public static func parse(_ text: String) -> KanbanBoard {
        var lanes: [Lane] = []
        var loose: [String] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                lanes.append(Lane(title: line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if !line.isEmpty {
                if lanes.isEmpty { loose.append(line) } else { lanes[lanes.count - 1].items.append(line) }
            }
        }
        if lanes.isEmpty { lanes = parse(standard).lanes }
        lanes[0].items.insert(contentsOf: loose, at: 0)
        return KanbanBoard(lanes: lanes)
    }

    public var text: String {
        lanes.map { (["# " + $0.title] + $0.items).joined(separator: "\n") }.joined(separator: "\n")
    }

    /// Einen Eintrag in eine andere Spalte (oder an eine andere Stelle) schieben.
    public mutating func move(lane: Int, index: Int, toLane: Int, at target: Int) {
        guard lanes.indices.contains(lane), lanes[lane].items.indices.contains(index), lanes.indices.contains(toLane) else { return }
        let item = lanes[lane].items.remove(at: index)
        var t = target
        if lane == toLane, target > index { t -= 1 }
        lanes[toLane].items.insert(item, at: min(max(t, 0), lanes[toLane].items.count))
    }
}

public struct KanbanLayout: Sendable {
    public static let inset = 12.0
    public static let laneGap = 10.0
    public static let headerHeight = 30.0
    public static let itemHeight = 34.0
    public static let itemGap = 6.0
    public static let laneWidth = 168.0

    public var lanes: [CGRect] = []
    public var items: [[CGRect]] = []

    public static func size(for board: KanbanBoard) -> CGSize {
        let n = Double(max(board.lanes.count, 1))
        let most = Double(board.lanes.map(\.items.count).max() ?? 0)
        return CGSize(width: 2 * inset + n * laneWidth + (n - 1) * laneGap,
                      height: 2 * inset + headerHeight + max(most, 2) * (itemHeight + itemGap) + itemGap)
    }

    public init(board: KanbanBoard, size: CGSize) {
        let n = Double(max(board.lanes.count, 1))
        let w = max((size.width - 2 * Self.inset - (n - 1) * Self.laneGap) / n, 40)
        for (i, lane) in board.lanes.enumerated() {
            let r = CGRect(x: Self.inset + Double(i) * (w + Self.laneGap), y: Self.inset, width: w, height: max(size.height - 2 * Self.inset, 1))
            lanes.append(r)
            items.append(lane.items.indices.map { j in
                CGRect(x: r.minX + 6, y: r.minY + Self.headerHeight + Self.itemGap + Double(j) * (Self.itemHeight + Self.itemGap),
                       width: r.width - 12, height: Self.itemHeight)
            })
        }
    }

    /// Welcher Eintrag liegt unter dem Punkt (Kartenkoordinaten)?
    public func item(at p: CGPoint) -> (lane: Int, index: Int)? {
        for (l, list) in items.enumerated() {
            if let i = list.firstIndex(where: { $0.contains(p) }) { return (l, i) }
        }
        return nil
    }

    /// Wohin ein Eintrag fällt: Spalte und Stelle darin.
    public func drop(at p: CGPoint) -> (lane: Int, index: Int)? {
        guard let l = lanes.firstIndex(where: { p.x >= $0.minX - Self.laneGap / 2 && p.x <= $0.maxX + Self.laneGap / 2 }) else {
            return p.x < (lanes.first?.minX ?? 0) ? (0, 0) : lanes.isEmpty ? nil : (lanes.count - 1, items.last?.count ?? 0)
        }
        let index = items[l].firstIndex { p.y < $0.midY } ?? items[l].count
        return (l, index)
    }
}
