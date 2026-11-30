import CoreGraphics
import Foundation
import Testing
@testable import PinnwerkKit

private let size = CGSize(width: 1000, height: 600)

private func near(_ a: Double, _ b: Double, _ eps: Double = 0.0001) -> Bool { abs(a - b) < eps }

@Test("S-006 Zoom bleibt zwischen 10 % und 400 %")
func zoomClamps() {
    #expect(Viewport(zoom: 9).zoom == 4)
    #expect(Viewport(zoom: 0.01).zoom == 0.1)
    #expect(Viewport(zoom: .nan).zoom == 1)
    var v = Viewport()
    v.setZoom(100, around: .zero, viewSize: size)
    #expect(v.zoom == 4)
    #expect(v.nextStep(up: true) == 4)
    v.setZoom(0, around: .zero, viewSize: size)
    #expect(v.nextStep(up: false) == 0.1)
}

@Test("S-006 Der Punkt unter dem Zeiger bleibt beim Zoomen stehen")
func zoomKeepsAnchor() {
    var v = Viewport(centerX: 300, centerY: -50, zoom: 1)
    let anchor = CGPoint(x: 820, y: 130)
    let before = v.canvasPoint(fromView: anchor, viewSize: size)
    for z in [0.25, 3.7, 0.1, 1.5] {
        v.setZoom(z, around: anchor, viewSize: size)
        let after = v.canvasPoint(fromView: anchor, viewSize: size)
        #expect(near(after.x, before.x) && near(after.y, before.y))
    }
}

@Test("Umrechnung Fenster ↔ Fläche ist umkehrbar")
func conversionRoundTrip() {
    let v = Viewport(centerX: 123, centerY: 456, zoom: 0.37)
    let p = CGPoint(x: 77, y: 512)
    let back = v.viewPoint(fromCanvas: v.canvasPoint(fromView: p, viewSize: size), viewSize: size)
    #expect(near(back.x, p.x) && near(back.y, p.y))
}

@Test("S-005 Verschieben folgt dem Finger, auch gezoomt")
func panFollowsFinger() {
    var v = Viewport(zoom: 2)
    let p = CGPoint(x: 500, y: 300)
    let canvasBefore = v.canvasPoint(fromView: p, viewSize: size)
    v.pan(byViewDelta: 40, -10)
    let moved = v.viewPoint(fromCanvas: canvasBefore, viewSize: size)
    #expect(near(moved.x, 540) && near(moved.y, 290))
}

@Test("Alles zeigen passt alle Karten ein, höchstens 100 %")
func fitting() {
    let fit = Viewport.fitting([CGRect(x: 0, y: 0, width: 4000, height: 100),
                                CGRect(x: 0, y: 900, width: 10, height: 10)], viewSize: size)
    #expect(fit.zoom < 1)
    let visible = fit.visibleCanvasRect(viewSize: size)
    #expect(visible.contains(CGRect(x: 0, y: 0, width: 4000, height: 910)))
    #expect(Viewport.fitting([CGRect(x: 0, y: 0, width: 10, height: 10)], viewSize: size).zoom == 1)
}

@Test("S-011 Mindestgröße 80 × 40")
func minimumSize() {
    let r = CardGeometry.resized(CGRect(x: 10, y: 10, width: 200, height: 100), bottomRight: CGPoint(x: 0, y: 0))
    #expect(r == CGRect(x: 10, y: 10, width: 80, height: 40))
    let big = CardGeometry.resized(CGRect(x: 10, y: 10, width: 200, height: 100), bottomRight: CGPoint(x: 410, y: 310))
    #expect(big == CGRect(x: 10, y: 10, width: 400, height: 300))
}

@Test("S-008 Klicktreffer und neue Karten liegen oben")
func hitTesting() {
    let a = UUID(), b = UUID()
    let items = [CardGeometry.Item(id: a, rect: CGRect(x: 0, y: 0, width: 100, height: 100), z: 0),
                 CardGeometry.Item(id: b, rect: CGRect(x: 50, y: 50, width: 100, height: 100), z: 3)]
    #expect(CardGeometry.topmost(at: CGPoint(x: 60, y: 60), in: items) == b)
    #expect(CardGeometry.topmost(at: CGPoint(x: 10, y: 10), in: items) == a)
    #expect(CardGeometry.topmost(at: CGPoint(x: 500, y: 500), in: items) == nil)
    #expect(CardGeometry.frontZ(items) == 4)
    #expect(CardGeometry.frontZ([]) == 0)
}

@Test("S-011 Griff wird unabhängig vom Zoom getroffen")
func handleHit() {
    let r = CGRect(x: 0, y: 0, width: 200, height: 100)
    #expect(CardGeometry.isOnHandle(CGPoint(x: 195, y: 95), of: r, zoom: 1))
    #expect(!CardGeometry.isOnHandle(CGPoint(x: 150, y: 95), of: r, zoom: 1))
    // Bei 25 % ist der Griff in Flächenpunkten viermal so groß.
    #expect(CardGeometry.isOnHandle(CGPoint(x: 160, y: 60), of: r, zoom: 0.25))
}

@Test("S-008 Leere Textkarten werden erkannt", arguments: [("", true), ("  \n\t", true), ("a", false), (" 🙂 ", false)])
func emptyText(_ text: String, _ empty: Bool) {
    #expect(CardGeometry.isEmptyText(text) == empty)
}

@Test("S-004 Boards verschieben wie in der Seitenleiste")
func boardOrder() {
    #expect(BoardOrder.moved(["A", "B", "C", "D"], from: [0], to: 3) == ["B", "C", "A", "D"])
    #expect(BoardOrder.moved(["A", "B", "C", "D"], from: [3], to: 0) == ["D", "A", "B", "C"])
    #expect(BoardOrder.moved(["A", "B", "C", "D"], from: [1, 2], to: 4) == ["A", "D", "B", "C"])
}

@MainActor
@Test("S-013 Speichern wird gebündelt und beim Beenden sofort ausgeführt")
func debouncer() async throws {
    var count = 0
    let d = Debouncer(delay: .milliseconds(100)) { count += 1 }
    d.schedule(); d.schedule(); d.schedule()
    #expect(count == 0)
    // Bis zu 3 s warten: parallel laufende Tests können den Hauptthread kurz belegen.
    for _ in 0..<60 where count == 0 { try await Task.sleep(for: .milliseconds(50)) }
    #expect(count == 1)
    d.schedule()
    d.flush()
    #expect(count == 2)
    try await Task.sleep(for: .milliseconds(200))
    #expect(count == 2)
    d.flush()
    #expect(count == 2)
}
