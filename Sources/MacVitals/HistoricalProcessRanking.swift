import Foundation

struct HistoricalProcessRanking: Sendable {
    static let timingAllowance: TimeInterval = 1.5

    let time: TimeInterval
    let recordedAt: Date
    let interval: TimeInterval
    let cpu: [RankedApplication<Double>]?
    let memoryGrowth: [RankedApplication<UInt64>]?

    static func at(_ time: TimeInterval, in history: [Self]) -> Self? {
        guard let reading = history.last(where: { $0.time <= time }),
              time - reading.time <= reading.interval + timingAllowance else { return nil }
        return reading
    }
}

struct RankedApplication<Value: Sendable>: Identifiable, Sendable {
    let id: String
    let name: String
    let value: Value
}

struct ApplicationMemoryHistory {
    private struct Sample {
        let time: TimeInterval
        let interval: TimeInterval
        let footprintByApp: [String: UInt64]
    }

    private var samples: [Sample] = []

    mutating func record(_ footprintByApp: [String: UInt64], at time: TimeInterval,
                         interval: TimeInterval) -> [String: UInt64]? {
        let target = time - 60
        if let baselineIndex = samples.lastIndex(where: { $0.time <= target }), baselineIndex > 0 {
            samples.removeFirst(baselineIndex)
        }
        let baseline = samples.first
        samples.append(Sample(time: time, interval: interval, footprintByApp: footprintByApp))

        guard let baseline, baseline.time <= target,
              target - baseline.time <= max(baseline.interval, interval) + HistoricalProcessRanking.timingAllowance
        else { return nil }

        var growth: [String: UInt64] = [:]
        for (app, footprint) in footprintByApp {
            let previous = baseline.footprintByApp[app, default: 0]
            if footprint > previous { growth[app] = footprint - previous }
        }
        return growth
    }
}
