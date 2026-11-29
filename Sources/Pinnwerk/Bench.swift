import AppKit
import QuartzCore
import SwiftData
import PinnwerkKit

/// S-014: Messlauf mit 500 Karten auf einer Testdatenbank in /tmp.
///   APP_STORE=/tmp/Pinnwerk-bench.store Pinnwerk --bench     (tools/bench.sh)
/// Misst die Öffnungszeit des Boards und den Bildtakt beim Verschieben und Zoomen.
/// Jedes Bild wird vom Bildschirmtakt (CADisplayLink) ausgelöst; gemessen werden der
/// Abstand zwischen zwei Bildern und die Arbeit auf dem Hauptthread je Bild.
@MainActor
enum Bench {
    static var requested: Bool { CommandLine.arguments.contains("--bench") }

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("BENCH abgelehnt: APP_STORE auf eine Datei in /tmp setzen")
            NSApp.terminate(nil)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            let board = makeBoard(in: model.container.mainContext)
            print("BENCH Board mit \(board.cards.count) Karten angelegt")

            // Öffnen: vom Auswählen bis die Ebenen gebaut und an den Bildschirm übergeben sind.
            let t0 = CACurrentMediaTime()
            model.selectedBoard = board.uid
            while model.canvas?.board?.uid != board.uid { try? await Task.sleep(for: .milliseconds(1)) }
            CATransaction.flush()
            let open = CACurrentMediaTime() - t0
            guard let canvas = model.canvas else { return }
            // Der Bildschirmtakt läuft nur für sichtbare Fenster: nach vorne holen.
            NSApp.activate()
            canvas.window?.makeKeyAndOrderFront(nil)
            // Nur der Aufbau der Fläche, ohne SwiftUI: zehnmal, Mittelwert.
            var builds: [Double] = []
            for _ in 0..<10 {
                canvas.show(nil)
                let t = CACurrentMediaTime()
                canvas.show(board)
                CATransaction.flush()
                builds.append(CACurrentMediaTime() - t)
            }
            print(String(format: "BENCH öffnen gesamt %.0f ms, Flächenaufbau Mittel %.0f ms, max %.0f ms",
                         open * 1000, builds.reduce(0, +) / Double(builds.count) * 1000, (builds.max() ?? 0) * 1000))
            try? await Task.sleep(for: .seconds(1))

            let size = canvas.bounds.size
            // 1. Verschieben bei 50 %: viele Karten gleichzeitig sichtbar.
            var v = Viewport(centerX: 3000, centerY: 1500, zoom: 0.5)
            canvas.setViewport(v)
            let pan = await FrameRecorder.run(on: canvas, seconds: 4) { i in
                v.pan(byViewDelta: 6 * cos(Double(i) / 40), 6 * sin(Double(i) / 40))
                canvas.setViewport(v)
            }
            report("verschieben 50 %", pan)

            // 2. Verschieben bei 10 %: alle 500 Karten im Bild (schlimmster Fall).
            v = Viewport(centerX: 3000, centerY: 1500, zoom: 0.1)
            canvas.setViewport(v)
            let panAll = await FrameRecorder.run(on: canvas, seconds: 4) { i in
                v.pan(byViewDelta: 4 * cos(Double(i) / 40), 4 * sin(Double(i) / 40))
                canvas.setViewport(v)
            }
            report("verschieben 10 % (alle 500 sichtbar)", panAll)

            // 3. Zoomen zwischen 10 % und 200 % um die Fenstermitte.
            v = Viewport(centerX: 3000, centerY: 1500, zoom: 1)
            canvas.setViewport(v)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let zoom = await FrameRecorder.run(on: canvas, seconds: 4) { i in
                let z = exp(log(0.1) + (log(2.0) - log(0.1)) * (0.5 + 0.5 * sin(Double(i) / 30)))
                v.setZoom(z, around: center, viewSize: size)
                canvas.setViewport(v)
            }
            report("zoomen 10–200 %", zoom)

            // Bildschirmfoto für docs/PERFORMANCE.md und die Snapshot-Seite board-500.
            if let dir = ProcessInfo.processInfo.environment["APP_SNAPSHOT"], !dir.isEmpty {
                try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    canvas.setViewport(Viewport(centerX: 2880, centerY: 1460, zoom: 0.33))
                    try? await Task.sleep(for: .seconds(1))
                    Snapshot.capture(to: "\(dir)/board-500-\(mode).png")
                }
            }
            print("BENCH done")
            NSApp.terminate(nil)
        }
    }

    private static func makeBoard(in context: ModelContext) -> Board {
        let board = Board(name: "500 Karten", sortIndex: 1000)
        context.insert(board)
        let texts = ["Einkauf", "Hütte am See reservieren, Anzahlung bis Freitag überweisen",
                     "Idee: Regal aus alten Weinkisten bauen. Maße notieren, Holz schleifen, ölen.",
                     "Termin", "Zitat aus dem Buch\nSeite 214", "Notiz 🙂"]
        for i in 0..<500 {
            let card = Card(kind: .text, x: Double(i % 25) * 240, y: Double(i / 25) * 150, width: 220, height: 120)
            card.text = "\(texts[i % texts.count]) · \(i + 1)"
            card.zIndex = i
            context.insert(card)
            card.board = board
        }
        try? context.save()
        return board
    }

    private static func report(_ name: String, _ r: FrameRecorder.Result) {
        print(String(format: "BENCH %@: %d Bilder in %.2f s = %.1f Bilder/s (Bildschirm %.0f Hz) · Bildabstand Mittel %.1f ms, 95 %% unter %.1f ms, max %.1f ms · über 33 ms: %d · Hauptthread je Bild Mittel %.2f ms, max %.2f ms",
                     name, r.frames, r.seconds, r.fps, r.refreshHz, r.meanInterval * 1000, r.p95Interval * 1000,
                     r.maxInterval * 1000, r.over33, r.meanWork * 1000, r.maxWork * 1000))
    }
}

/// Zeichnet je Bildschirmbild einen Schritt und misst die Abstände.
@MainActor
final class FrameRecorder: NSObject {
    struct Result {
        var frames = 0, seconds = 0.0, fps = 0.0, refreshHz = 0.0
        var meanInterval = 0.0, p95Interval = 0.0, maxInterval = 0.0, over33 = 0
        var meanWork = 0.0, maxWork = 0.0
    }

    private let step: (Int) -> Void
    private let seconds: Double
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []
    private var work: [CFTimeInterval] = []
    private var refresh = 0.0
    private var done: CheckedContinuation<Result, Never>?

    private init(seconds: Double, step: @escaping (Int) -> Void) {
        self.seconds = seconds
        self.step = step
    }

    static func run(on view: NSView, seconds: Double, step: @escaping (Int) -> Void) async -> Result {
        let recorder = FrameRecorder(seconds: seconds, step: step)
        return await withCheckedContinuation { continuation in
            recorder.done = continuation
            let link = view.displayLink(target: recorder, selector: #selector(tick(_:)))
            recorder.link = link
            link.add(to: .main, forMode: .common)
            // Sicherung: Liefert der Bildschirm keinen Takt (Fenster verdeckt), nach
            // doppelter Laufzeit mit dem abbrechen, was bis dahin gemessen wurde.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds * 2 + 1))
                recorder.stop()
            }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        stamps.append(link.timestamp)
        if link.duration > 0 { refresh = 1 / link.duration }
        let t = CACurrentMediaTime()
        step(stamps.count)
        CATransaction.flush()
        work.append(CACurrentMediaTime() - t)
        if let first = stamps.first, link.timestamp - first >= seconds { stop() }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        done?.resume(returning: result())
        done = nil
    }

    private func result() -> Result {
        var r = Result()
        let intervals = zip(stamps.dropFirst(), stamps).map { $0 - $1 }.sorted()
        r.frames = stamps.count
        r.seconds = (stamps.last ?? 0) - (stamps.first ?? 0)
        r.fps = r.seconds > 0 ? Double(r.frames - 1) / r.seconds : 0
        r.refreshHz = refresh
        r.meanInterval = intervals.reduce(0, +) / Double(max(intervals.count, 1))
        r.p95Interval = intervals.isEmpty ? 0 : intervals[min(intervals.count - 1, Int(Double(intervals.count) * 0.95))]
        r.maxInterval = intervals.last ?? 0
        r.over33 = intervals.filter { $0 > 0.0334 }.count
        r.meanWork = work.reduce(0, +) / Double(max(work.count, 1))
        r.maxWork = work.max() ?? 0
        return r
    }
}
