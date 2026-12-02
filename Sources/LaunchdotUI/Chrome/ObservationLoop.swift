import Observation

@MainActor
final class ObservationLoop<Value> {
    private let read: @MainActor () -> Value
    private let onValue: @MainActor (Value) -> Void
    private var generation = 0
    private(set) var isRunning = false

    init(read: @escaping @MainActor () -> Value, onValue: @escaping @MainActor (Value) -> Void) {
        self.read = read
        self.onValue = onValue
    }

    func start() {
        generation += 1
        isRunning = true
        track(generation: generation)
    }

    func stop() {
        generation += 1
        isRunning = false
    }

    private func track(generation: Int) {
        guard generation == self.generation else { return }
        let value = withObservationTracking {
            read()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, generation == self.generation else { return }
                self.track(generation: generation)
            }
        }
        onValue(value)
    }
}
