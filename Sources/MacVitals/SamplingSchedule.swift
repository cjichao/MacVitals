import Foundation

struct SamplingSchedule {
    private let clock: ContinuousClock
    private let interval: Duration
    private var next: ContinuousClock.Instant

    init(seconds: Int, initialDelay: TimeInterval = 0) {
        let clock = ContinuousClock()
        self.clock = clock
        interval = .seconds(seconds)
        next = clock.now + .seconds(max(0, initialDelay))
    }

    func waitUntilNextSample() async throws {
        try await clock.sleep(until: next, tolerance: .milliseconds(60))
        try Task.checkCancellation()
    }

    mutating func advance() {
        next += interval
        let now = clock.now
        if next <= now { next = now + interval }
    }
}
