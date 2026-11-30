import AppKit
import SwiftData
import UserNotifications
import PinnwerkKit

/// Ob Pinnwerk Mitteilungen zeigen darf.
enum ReminderPermission: Sendable { case notAsked, allowed, denied }

/// Die Mitteilungen von macOS, hinter einem Protokoll: Testläufe nehmen `RecordingReminderCenter`
/// und schicken nie eine echte Mitteilung.
@MainActor
protocol ReminderCenter: AnyObject {
    func permission() async -> ReminderPermission
    func requestPermission() async -> Bool
    func scheduledIDs() async -> [String]
    func schedule(_ reminder: PlannedReminder) async
    func cancel(_ ids: [String])
}

/// Die echte Mitteilungszentrale.
@MainActor
final class SystemReminderCenter: ReminderCenter {
    private var center: UNUserNotificationCenter { .current() }

    func permission() async -> ReminderPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func scheduledIDs() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(PlannedReminder.prefix) }
    }

    func schedule(_ reminder: PlannedReminder) async {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = ["card": reminder.cardID.uuidString]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    func cancel(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Für Testläufe: merkt sich, was geplant wäre. Die Erlaubnis lässt sich vorgeben.
@MainActor
final class RecordingReminderCenter: ReminderCenter {
    var granted: ReminderPermission = .notAsked
    var answer = true
    private(set) var requests = 0
    private(set) var scheduled: [String: PlannedReminder] = [:]

    func permission() async -> ReminderPermission { granted }
    func requestPermission() async -> Bool {
        requests += 1
        granted = answer ? .allowed : .denied
        return answer
    }
    func scheduledIDs() async -> [String] { Array(scheduled.keys) }
    func schedule(_ reminder: PlannedReminder) async { scheduled[reminder.id] = reminder }
    func cancel(_ ids: [String]) { for id in ids { scheduled[id] = nil } }
}

/// Hält die geplanten Mitteilungen im Takt mit den Aufgabenlisten (S-051). Läuft nach jedem
/// Speichern. Nach der Erlaubnis gefragt wird erst, wenn es die erste Erinnerung gibt.
@MainActor
final class Reminders {
    let center: ReminderCenter
    /// Was zuletzt geplant wurde, damit unveränderte Erinnerungen nicht neu geplant werden.
    private var planned: [String: PlannedReminder] = [:]
    private var running: Task<Void, Never>?
    private var again = false
    private var toldDenied = false
    private var started = false
    var onDenied: () -> Void = {}

    init(center: ReminderCenter) { self.center = center }

    func sync(_ context: ModelContext) {
        let wanted = Dictionary(PlannedReminder.all(in: context).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard wanted != planned || !started else { return }
        started = true
        if running != nil { again = true; return }
        running = Task { [weak self] in
            await self?.apply(wanted)
            guard let self else { return }
            self.running = nil
            if self.again { self.again = false; self.sync(context) }
        }
    }

    /// Wartet, bis der laufende Abgleich fertig ist (Selbsttest).
    func settle() async {
        while let task = running { await task.value }
    }

    private func apply(_ wanted: [String: PlannedReminder]) async {
        let existing = Set(await center.scheduledIDs())
        let stale = existing.subtracting(wanted.keys)
        if !stale.isEmpty { center.cancel(Array(stale)) }
        guard !wanted.isEmpty else { planned = [:]; return }
        var permission = await center.permission()
        if permission == .notAsked { permission = await center.requestPermission() ? .allowed : .denied }
        guard permission == .allowed else {
            planned = [:]
            if !toldDenied { toldDenied = true; onDenied() }
            return
        }
        for (id, reminder) in wanted where planned[id] != reminder || !existing.contains(id) {
            await center.schedule(reminder)
        }
        planned = wanted
    }
}
