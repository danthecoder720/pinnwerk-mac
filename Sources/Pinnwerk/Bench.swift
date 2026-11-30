import AppKit
import QuartzCore
import SwiftData
import PinnwerkKit

/// S-014, S-017: Messlauf mit 500 Karten (davon 100 Bilder) auf einer Testdatenbank in /tmp.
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
            let setup = CACurrentMediaTime()
            let board = makeBoard(in: model.container.mainContext, images: model.images)
            let imageCount = board.cards.filter { $0.kind == .image }.count
            let arrowCount = board.cards.filter { $0.kind == .arrow }.count
            let strokeCount = board.cards.filter { $0.kind == .stroke }.count
            print(String(format: "BENCH Board mit %d Karten, %d Pfeilen und %d Strichen angelegt, davon %d Bilder (1600 × 1200) in %.1f s importiert",
                         board.cards.count - arrowCount - strokeCount, arrowCount, strokeCount, imageCount, CACurrentMediaTime() - setup))
            print(String(format: "BENCH Speicher vor dem Öffnen: %.0f MB", memoryMB()))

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

            // Bilder: Wie lange, bis alle sichtbaren Bilder bei 10 % geladen sind, und wie viel Speicher.
            canvas.setViewport(Viewport(centerX: 3000, centerY: 1500, zoom: 0.1))
            let tLoad = CACurrentMediaTime()
            try? await Task.sleep(for: .milliseconds(300))
            while canvas.imagesLoading > 0 { try? await Task.sleep(for: .milliseconds(10)) }
            print(String(format: "BENCH alle %d Bilder bei 10 %% geladen nach %.2f s (Ruhepause 0,18 s eingerechnet), Speicher %.0f MB",
                         imageCount, CACurrentMediaTime() - tLoad, memoryMB()))
            canvas.setViewport(Viewport(centerX: 3000, centerY: 1500, zoom: 1))
            try? await Task.sleep(for: .milliseconds(300))
            while canvas.imagesLoading > 0 { try? await Task.sleep(for: .milliseconds(10)) }
            try? await Task.sleep(for: .milliseconds(300))
            print(String(format: "BENCH bei 100 %% (nur Bilder in Sichtweite geladen): Speicher %.0f MB", memoryMB()))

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

    /// Arbeitsspeicher der App (wie in der Aktivitätsanzeige, „Speicher“), in MB.
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    /// 500 Karten, jede fünfte ein Foto (100 eigene Bilddateien, wie aus dem Finder gezogen).
    private static func makeBoard(in context: ModelContext, images: ImageStore) -> Board {
        let board = Board(name: "500 Karten", sortIndex: 1000)
        context.insert(board)
        let tmp = URL(fileURLWithPath: "/tmp/Pinnwerk-bench-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let texts = ["Einkauf", "Hütte am See reservieren, Anzahlung bis Freitag überweisen",
                     "Idee: Regal aus alten Weinkisten bauen. Maße notieren, Holz schleifen, ölen.",
                     "Termin", "Zitat aus dem Buch\nSeite 214", "Notiz 🙂"]
        var cards: [Card] = []
        for i in 0..<500 {
            let card = Card(kind: .text, x: Double(i % 25) * 240, y: Double(i / 25) * 150, width: 220, height: 120)
            card.text = "\(texts[i % texts.count]) · \(i + 1)"
            if i % 5 == 2 {
                let file = tmp.appending(path: "Foto \(i).jpg")
                if TestImages.write(to: file, width: 1600, height: 1200, hue: Double(i % 37) / 37),
                   let item = try? images.importFile(at: file) {
                    card.kind = .image
                    card.imageFile = item.fileName
                    card.text = "Foto \(i).jpg"
                    card.width = 160
                    card.height = 120
                }
            }
            // Phase 10c: 25 Linkkarten mit Vorschaubild und 25 Audiokarten.
            if i % 20 == 7, let last = cards.last(where: { $0.kind == .image }) {
                card.kind = .link
                card.linkURL = "https://www.beispiel.de/seite-\(i)"
                card.linkTitle = "Vorschau \(i)"
                card.imageFile = last.imageFile
                card.height = 150
            } else if i % 20 == 17 {
                card.kind = .audio
                card.text = "Lied \(i)"
                card.artist = "Band"
                card.duration = 200
                card.imageFile = cards.last(where: { $0.kind == .image })?.imageFile ?? ""
                card.height = 84
            } else if i % 20 == 11 {
                // Phase 11: 25 Aufgabenlisten mit fünf Aufgaben, eine davon überfällig.
                card.kind = .tasks
                card.items = TaskList.encode((0..<5).map {
                    TaskItem(text: "Aufgabe \($0 + 1)", done: $0 == 0, due: $0 == 1 ? Date.now.addingTimeInterval(-3600) : nil, remind: false)
                })
                card.height = TaskLayout.height(count: 5)
            } else if i % 20 == 13 {
                // und 25 Farbkarten.
                card.kind = .swatch
                card.swatch = SwatchColor(h: Double(i % 360), s: 0.6, l: 0.5).hex
                card.text = "Farbe \(i)"
                card.width = SwatchLayout.size.width
                card.height = SwatchLayout.size.height
            }
            // Phase 10: jede dritte Textkarte ist ein Notizzettel.
            if card.kind == .text && i % 3 == 0 { card.color = CardColor.allCases[i % CardColor.allCases.count].rawValue }
            card.zIndex = i
            context.insert(card)
            card.board = board
            cards.append(card)
        }
        // Phase 10: 150 Pfeile zu den rechten Nachbarn.
        for i in stride(from: 0, to: 500, by: 3) where i % 25 != 24 && i + 1 < cards.count {
            let arrow = Card(kind: .arrow, x: 0, y: 0, width: 1, height: 1)
            arrow.fromCard = cards[i].uid
            arrow.toCard = cards[i + 1].uid
            arrow.color = i % 2 == 0 ? CardColor.coral.rawValue : ""
            context.insert(arrow)
            arrow.board = board
        }
        // Phase 10b: 100 Striche mit je 80 Punkten, verteilt über die Fläche, alle drei Stifte.
        for i in 0..<100 {
            let ox = Double(i % 10) * 420 + 40, oy = Double(i / 10) * 300 + 150
            let points = (0..<80).map { j -> CGPoint in
                let t = Double(j) / 79
                return CGPoint(x: ox + t * 300, y: oy + 30 * sin(t * 12 + Double(i)))
            }
            let pen = Pen.allCases[i % Pen.allCases.count]
            guard let stroke = StrokeGeometry.card(points: points, pen: pen, color: CardColor.allCases[i % 6]) else { continue }
            stroke.zIndex = 500 + i
            context.insert(stroke)
            stroke.board = board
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
