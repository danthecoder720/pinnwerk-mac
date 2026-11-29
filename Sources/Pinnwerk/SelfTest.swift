import AppKit
import SwiftData
import PinnwerkKit

/// Selbsttest: ruft die echten Funktionen der App auf einer Testdatenbank auf,
/// schreibt PASS oder FAIL je Prüfung und beendet sich mit 0 oder 1.
///   APP_STORE=/tmp/Pinnwerk-self.store ~/Applications/Pinnwerk.app/Contents/MacOS/Pinnwerk --selftest
/// (tools/selftest.sh macht das.) Für jede Story mit Logik kommt eine Prüfung dazu.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Gelesen von AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST abgelehnt: APP_STORE auf eine Datei in /tmp setzen")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let context = model.container.mainContext

            let before = model.boards().count
            let first = model.addBoard()
            check("S-001 Neues Board legt ein Board an", model.boards().count == before + 1)
            check("S-001 das neue Board ist ausgewählt", model.selectedBoard == first.uid)
            let second = model.addBoard()
            check("S-001 zweites Board heißt „Neues Board 2“",
                  second.name == "Neues Board 2", "heißt „\(second.name)“")

            let card = Card(kind: .text, x: 0, y: 0)
            context.insert(card)
            card.board = second
            try? context.save()
            let secondID = second.uid
            model.deleteBoard(second)
            check("S-003 Löschen entfernt das Board", model.board(secondID) == nil)
            check("S-003 Löschen entfernt seine Karten",
                  ((try? context.fetchCount(FetchDescriptor<Card>())) ?? -1) == 0)
            check("S-003 danach ist das Board darüber ausgewählt", model.selectedBoard == first.uid)

            print(failures == 0 ? "SELFTEST PASS \(count) Prüfungen" : "SELFTEST FAIL \(failures) von \(count) Prüfungen")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Beendet über NSApp.terminate, nie exit(), und schließt vorher Sheets.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
