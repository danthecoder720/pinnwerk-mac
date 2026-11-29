import Foundation

/// Führt eine Aktion erst aus, wenn eine Weile nichts mehr passiert ist (S-013:
/// spätestens 1 Sekunde nach der letzten Eingabe speichern). `flush()` führt
/// sie sofort aus, zum Beispiel beim Beenden.
@MainActor
public final class Debouncer {
    private let delay: Duration
    private let action: @MainActor () -> Void
    private var task: Task<Void, Never>?
    public private(set) var isPending = false

    public init(delay: Duration, action: @escaping @MainActor () -> Void) {
        self.delay = delay
        self.action = action
    }

    public func schedule() {
        task?.cancel()
        isPending = true
        task = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.fire()
        }
    }

    public func flush() {
        guard isPending else { return }
        task?.cancel()
        fire()
    }

    private func fire() {
        isPending = false
        task = nil
        action()
    }
}
