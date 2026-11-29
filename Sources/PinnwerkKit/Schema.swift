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

public enum CardKind: String, Codable, Sendable, CaseIterable {
    case text, image, link
}

public typealias Board = SchemaV1.Board
public typealias Card = SchemaV1.Card

public enum PinnwerkMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}

public enum PinnwerkStore {
    public static var schema: Schema { Schema(versionedSchema: SchemaV1.self) }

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
