import Foundation
import SwiftData

// Das Datenmodell von Pinnwerk, versioniert ab Version 1.
//
// Regeln, damit keine Daten verloren gehen:
// - Ein veröffentlichtes Schema (SchemaV1) wird nie mehr verändert.
// - Jede Änderung bekommt ein neues SchemaVn mit eigenen Modellklassen und
//   eine MigrationStage in PinnwerkMigrationPlan.
// - Die typealiases unten zeigen immer auf die neueste Version.

public enum SchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    /// Eine benannte, freie Fläche mit Karten.
    @Model
    public final class Board {
        /// Feste ID für Auswahl, Sicherung und Kopieren. persistentModelID ändert sich beim ersten Speichern.
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        /// Ausschnitt: die Flächenkoordinate in der Mitte des Fensters und die Zoomstufe (1 = 100 %).
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    /// Ein Element auf der Fläche: Text-, Bild- oder Linkkarte.
    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        /// CardKind.rawValue. Als Text gespeichert, damit neue Arten keine Migration brauchen.
        public var kindRaw: String = CardKind.text.rawValue
        /// Position (obere linke Ecke) und Größe in Flächenkoordinaten (Punkte bei 100 %).
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        /// Dateiname im Bilder-Ordner der App, leer bei Text- und Linkkarten.
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

/// Version 2 (Phase 9, Ordnen): Unterboards, Board-Verknüpfungen, Spalten, Fach „Unsortiert“,
/// fixierte Karten. Nur neue Felder mit Standardwerten, darum reicht eine leichte Migration.
public enum SchemaV2: VersionedSchema {
    public static let versionIdentifier = Schema.Version(2, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        /// Neu in V2: Das Board liegt als Board-Karte in einem anderen Board (S-032).
        /// Sein übergeordnetes Board ist das Board der Karte, die darauf zeigt. Zeigt keine
        /// Karte mehr darauf (gelöscht), ist es verwaist und wird beim nächsten Start aufgeräumt.
        public var isNested: Bool = false
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        /// Text, bei Spalten der Titel.
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        /// Neu in V2: Board-Karten und Verknüpfungen zeigen auf dieses Board (S-032, S-033).
        public var refBoard: UUID?
        /// Neu in V2: Die Karte steckt in dieser Spalte, an Stelle `order` (S-035).
        public var columnUID: UUID?
        /// Neu in V2: Reihenfolge in der Spalte bzw. im Fach „Unsortiert“.
        public var order: Int = 0
        /// Neu in V2: Die Karte liegt im Fach „Unsortiert“ ihres Boards, nicht auf der Fläche (S-036).
        public var inInbox: Bool = false
        /// Neu in V2: „Position fixieren“ (S-037).
        public var locked: Bool = false

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

/// Version 3 (Phase 10, Kreativ): Farben für Karten und Boards, Board-Symbole, Pfeile
/// zwischen Karten. Nur neue Felder mit Standardwerten, darum reicht eine leichte Migration.
public enum SchemaV3: VersionedSchema {
    public static let versionIdentifier = Schema.Version(3, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Neu in V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Neu in V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Neu in V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Neu in V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

public enum SchemaV4: VersionedSchema {
    public static let versionIdentifier = Schema.Version(4, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Seit V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Seit V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Seit V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Seit V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?
        /// Neu in V4: Striche (CardKind.stroke, S-044): der Stift (Pen.rawValue) und die Punkte,
        /// auf das Kartenrechteck bezogen (StrokeGeometry.encode).
        public var pen: String = ""
        public var ink: Data = Data()

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

public enum SchemaV5: VersionedSchema {
    public static let versionIdentifier = Schema.Version(5, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Seit V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Seit V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Seit V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Seit V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?
        /// Seit V4: Striche (CardKind.stroke, S-044): der Stift (Pen.rawValue) und die Punkte,
        /// auf das Kartenrechteck bezogen (StrokeGeometry.encode).
        public var pen: String = ""
        public var ink: Data = Data()
        /// Neu in V5: Audiokarten (CardKind.audio, S-048): Datei im Audio-Ordner, Dauer in
        /// Sekunden und Künstler. Bei Spotify-Linkkarten steht hier der Künstler (S-049).
        public var mediaFile: String = ""
        public var duration: Double = 0
        public var artist: String = ""

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

public enum SchemaV6: VersionedSchema {
    public static let versionIdentifier = Schema.Version(6, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Seit V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Seit V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Seit V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Seit V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?
        /// Seit V4: Striche (CardKind.stroke, S-044): der Stift (Pen.rawValue) und die Punkte,
        /// auf das Kartenrechteck bezogen (StrokeGeometry.encode).
        public var pen: String = ""
        public var ink: Data = Data()
        /// Seit V5: Audiokarten (CardKind.audio, S-048): Datei im Audio-Ordner, Dauer in
        /// Sekunden und Künstler. Bei Spotify-Linkkarten steht hier der Künstler (S-049).
        public var mediaFile: String = ""
        public var duration: Double = 0
        public var artist: String = ""
        /// Neu in V6: Aufgabenlisten (CardKind.tasks, S-050): die Aufgaben als JSON
        /// (TaskList.encode). Farbkarten (CardKind.swatch, S-052): Farbwert „#RRGGBB“ und das
        /// gewählte Format (SwatchFormat.rawValue).
        public var items: Data = Data()
        public var swatch: String = ""
        public var swatchFormat: String = ""

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }
}

public enum SchemaV7: VersionedSchema {
    public static let versionIdentifier = Schema.Version(7, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self, TrashItem.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Seit V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Seit V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Seit V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Seit V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?
        /// Seit V4: Striche (CardKind.stroke, S-044): der Stift (Pen.rawValue) und die Punkte,
        /// auf das Kartenrechteck bezogen (StrokeGeometry.encode).
        public var pen: String = ""
        public var ink: Data = Data()
        /// Seit V5: Audiokarten (CardKind.audio, S-048): Datei im Audio-Ordner, Dauer in
        /// Sekunden und Künstler. Bei Spotify-Linkkarten steht hier der Künstler (S-049).
        public var mediaFile: String = ""
        public var duration: Double = 0
        public var artist: String = ""
        /// Neu in V6: Aufgabenlisten (CardKind.tasks, S-050): die Aufgaben als JSON
        /// (TaskList.encode). Farbkarten (CardKind.swatch, S-052): Farbwert „#RRGGBB“ und das
        /// gewählte Format (SwatchFormat.rawValue).
        public var items: Data = Data()
        public var swatch: String = ""
        public var swatchFormat: String = ""

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// Neu in V7: ein Eintrag im Papierkorb (S-054). Gelöschte Karten oder ein gelöschtes Board
    /// samt Unterboards, als JSON (Trash.Payload). Nach 30 Tagen wird der Eintrag entfernt.
    @Model
    public final class TrashItem {
        public var uid: UUID = UUID()
        public var deletedAt: Date = Date.now
        /// "board" oder "cards" (Trash.Kind.rawValue).
        public var kindRaw: String = "cards"
        /// Was die Liste zeigt, z. B. der Boardname oder der Anfang der ersten Karte.
        public var title: String = ""
        /// Board, auf dem die Karten lagen, und sein Name zum Zeitpunkt des Löschens.
        public var originBoard: UUID?
        public var originName: String = ""
        public var cardCount: Int = 0
        public var payload: Data = Data()

        public init() {}
    }
}

public enum SchemaV8: VersionedSchema {
    public static let versionIdentifier = Schema.Version(8, 0, 0)
    public static var models: [any PersistentModel.Type] { [Board.self, Card.self, TrashItem.self] }

    @Model
    public final class Board {
        public var uid: UUID = UUID()
        public var name: String = ""
        public var sortIndex: Int = 0
        public var createdAt: Date = Date.now
        public var viewportX: Double = 0
        public var viewportY: Double = 0
        public var zoom: Double = 1
        public var isNested: Bool = false
        /// Seit V3: CardColor.rawValue; leer = automatisch, aus der ID abgeleitet (S-043).
        public var color: String = ""
        /// Seit V3: SF-Symbol-Name aus BoardSymbol.all; leer = Standardsymbol (S-043).
        public var symbol: String = ""
        /// Neu in V8: Hintergrund des Boards (S-058). Muster (BoardPattern.rawValue, leer = Punkte),
        /// Farbe (CardColor.rawValue, leer = ohne) und ein Bild aus dem Bilder-Ordner (leer = keins).
        public var background: String = ""
        public var backgroundColor: String = ""
        public var backgroundImage: String = ""
        @Relationship(deleteRule: .cascade, inverse: \Card.board)
        public var cards: [Card] = []

        public init(name: String, sortIndex: Int) {
            self.name = name
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Card {
        public var uid: UUID = UUID()
        public var board: Board?
        public var kindRaw: String = CardKind.text.rawValue
        public var x: Double = 0
        public var y: Double = 0
        public var width: Double = 200
        public var height: Double = 120
        public var zIndex: Int = 0
        public var text: String = ""
        public var linkURL: String = ""
        public var linkTitle: String = ""
        public var imageFile: String = ""
        public var createdAt: Date = Date.now
        public var modifiedAt: Date = Date.now
        public var refBoard: UUID?
        public var columnUID: UUID?
        public var order: Int = 0
        public var inInbox: Bool = false
        public var locked: Bool = false
        /// Seit V3: CardColor.rawValue; leer = ohne Farbe. Eine Textkarte mit Farbe ist ein
        /// Notizzettel (S-039, S-040), bei Pfeilen die Strichfarbe (S-042).
        public var color: String = ""
        /// Seit V3: Pfeile (CardKind.arrow) verbinden diese beiden Karten (S-041).
        public var fromCard: UUID?
        public var toCard: UUID?
        /// Seit V4: Striche (CardKind.stroke, S-044): der Stift (Pen.rawValue) und die Punkte,
        /// auf das Kartenrechteck bezogen (StrokeGeometry.encode).
        public var pen: String = ""
        public var ink: Data = Data()
        /// Seit V5: Audiokarten (CardKind.audio, S-048): Datei im Audio-Ordner, Dauer in
        /// Sekunden und Künstler. Bei Spotify-Linkkarten steht hier der Künstler (S-049).
        public var mediaFile: String = ""
        public var duration: Double = 0
        public var artist: String = ""
        /// Neu in V6: Aufgabenlisten (CardKind.tasks, S-050): die Aufgaben als JSON
        /// (TaskList.encode). Farbkarten (CardKind.swatch, S-052): Farbwert „#RRGGBB“ und das
        /// gewählte Format (SwatchFormat.rawValue).
        public var items: Data = Data()
        public var swatch: String = ""
        public var swatchFormat: String = ""
        /// Neu in V8: Schriftart (CardFont.rawValue, leer = System, S-061) und bei Formen
        /// (CardKind.shape, S-060) die Form (ShapeKind.rawValue). Sticker (S-059) haben ihr Emoji in `text`.
        public var font: String = ""
        public var shape: String = ""

        public var kind: CardKind {
            get { CardKind(rawValue: kindRaw) ?? .text }
            set { kindRaw = newValue.rawValue }
        }

        public init(kind: CardKind, x: Double, y: Double, width: Double = 200, height: Double = 120) {
            self.kindRaw = kind.rawValue
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// Neu in V7: ein Eintrag im Papierkorb (S-054). Gelöschte Karten oder ein gelöschtes Board
    /// samt Unterboards, als JSON (Trash.Payload). Nach 30 Tagen wird der Eintrag entfernt.
    @Model
    public final class TrashItem {
        public var uid: UUID = UUID()
        public var deletedAt: Date = Date.now
        /// "board" oder "cards" (Trash.Kind.rawValue).
        public var kindRaw: String = "cards"
        /// Was die Liste zeigt, z. B. der Boardname oder der Anfang der ersten Karte.
        public var title: String = ""
        /// Board, auf dem die Karten lagen, und sein Name zum Zeitpunkt des Löschens.
        public var originBoard: UUID?
        public var originName: String = ""
        public var cardCount: Int = 0
        public var payload: Data = Data()

        public init() {}
    }
}

public enum CardKind: String, Codable, Sendable, CaseIterable {
    case text, image, link
    /// Phase 9: Board-Karte (Unterboard), Verknüpfung zu einem Board, Spalte.
    case board, shortcut, column
    /// Phase 10: Pfeil von `fromCard` zu `toCard`. Liegt nicht als Karte auf der Fläche.
    case arrow
    /// Phase 10b: ein Strich mit einem Stift (S-044). Liegt wie eine Karte auf der Fläche.
    case stroke
    /// Phase 10c: eine Audiodatei zum Abspielen (S-048).
    case audio
    /// Phase 11: Aufgabenliste (S-050) und Farbkarte (S-052).
    case tasks, swatch
    /// Gestalten: Sticker mit einem Emoji (S-059) und Form mit Text (S-060).
    case sticker, shape
    /// Ordnen: Rahmen um Karten (S-065), Tabelle (S-066), Zeitstrahl (S-067), Kanban (S-068).
    /// Ihr Inhalt steht als Text in `text`; kein neues Datenbankfeld nötig.
    case frame, table, timeline, kanban
}

public typealias Board = SchemaV8.Board
public typealias Card = SchemaV8.Card
public typealias TrashItem = SchemaV8.TrashItem

public enum PinnwerkMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self, SchemaV8.self] }
    public static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
         .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
         .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
         .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
         .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
         .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
         .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self)]
    }
}

public enum PinnwerkStore {
    public static var schema: Schema { Schema(versionedSchema: SchemaV8.self) }

    /// Öffnet die Datenbank an `url` mit Migrationsplan.
    public static func container(at url: URL) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: PinnwerkMigrationPlan.self,
                           configurations: ModelConfiguration(schema: schema, url: url))
    }

    /// Eine leere Datenbank nur im Arbeitsspeicher, für Unit-Tests.
    public static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: PinnwerkMigrationPlan.self,
                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
