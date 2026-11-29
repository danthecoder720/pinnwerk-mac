import Foundation
import SwiftData
import Testing
@testable import PinnwerkKit

// Alle Tests laufen mit einer eigenen Datenbank im Arbeitsspeicher, nie mit echten Daten.

@Test("Boardnamen werden bereinigt", arguments: [
    ("Reiseideen", "Reiseideen"),
    ("  Reise   ideen \n", "Reise ideen"),
])
func cleansNames(_ input: String, expected: String) {
    #expect(BoardName.clean(input) == expected)
}

@Test("Leere Namen werden abgelehnt", arguments: ["", "   ", "\n\t"])
func rejectsEmptyNames(_ input: String) {
    #expect(BoardName.clean(input) == nil)
}

@Test("Neue Boards werden durchnummeriert")
func numbersDefaultNames() {
    #expect(BoardName.nextDefault(existing: []) == "Neues Board")
    #expect(BoardName.nextDefault(existing: ["Neues Board"]) == "Neues Board 2")
    #expect(BoardName.nextDefault(existing: ["Neues Board", "Neues Board 2"]) == "Neues Board 3")
    #expect(BoardName.nextDefault(existing: ["Neues Board 2"]) == "Neues Board")
}

@MainActor
@Test("Löschen eines Boards löscht seine Karten, andere bleiben")
func cascadeDelete() throws {
    let container = try PinnwerkStore.inMemory()
    let context = container.mainContext
    let a = Board(name: "A", sortIndex: 0)
    let b = Board(name: "B", sortIndex: 1)
    context.insert(a)
    context.insert(b)
    for i in 0..<3 {
        let card = Card(kind: .text, x: Double(i) * 10, y: 0)
        context.insert(card)
        card.board = a
    }
    let other = Card(kind: .text, x: 0, y: 0)
    context.insert(other)
    other.board = b
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<Card>()) == 4)

    context.delete(a)
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<Board>()) == 1)
    #expect(try context.fetchCount(FetchDescriptor<Card>()) == 1)
}

@MainActor
@Test("Eine V1-Datenbank auf der Platte bleibt nach erneutem Öffnen vollständig")
func reopensStoreOnDisk() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "PinnwerkTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "Test.store")
    let uid: UUID
    do {
        let container = try PinnwerkStore.container(at: url)
        let board = Board(name: "Reiseideen", sortIndex: 0)
        board.zoom = 0.5
        board.viewportX = 120
        container.mainContext.insert(board)
        let card = Card(kind: .text, x: 10, y: 20)
        card.text = "Zeile 1\nZeile 2 🙂"
        container.mainContext.insert(card)
        card.board = board
        try container.mainContext.save()
        uid = card.uid
    }
    let container = try PinnwerkStore.container(at: url)
    let boards = try container.mainContext.fetch(FetchDescriptor<Board>())
    #expect(boards.count == 1)
    #expect(boards.first?.zoom == 0.5)
    #expect(boards.first?.viewportX == 120)
    #expect(boards.first?.cards.first?.uid == uid)
    #expect(boards.first?.cards.first?.text == "Zeile 1\nZeile 2 🙂")
    #expect(boards.first?.cards.first?.kind == .text)
}
