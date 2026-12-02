import Foundation
import Observation
import UserNotifications

enum LoadAlert: CaseIterable {
    case cpu, gpu, memory

    func isHigh(_ sample: TelemetrySample) -> Bool {
        switch self {
        case .cpu: (sample.cpu ?? 0) > 0.90
        case .gpu: (sample.gpu?.fraction ?? 0) > 0.90
        case .memory:
            sample.memory?.pressure == .warning || sample.memory?.pressure == .critical
        }
    }

    var message: String {
        switch self {
        case .cpu: "CPU 使用率持续超过 90%"
        case .gpu: "GPU 使用率持续超过 90%"
        case .memory: "内存压力持续偏高"
        }
    }
}

struct SustainedLoad {
    static let duration: TimeInterval = 30
    private var previous: (time: TimeInterval, interval: RefreshInterval)?
    private var started: [LoadAlert: TimeInterval] = [:]
    private var reported: Set<LoadAlert> = []

    mutating func update(_ sample: TelemetrySample) -> [LoadAlert] {
        if let previous {
            let elapsed = sample.time - previous.time
            if elapsed > max(previous.interval.maximumGap, sample.refreshInterval.maximumGap) || elapsed < 0 {
                started.removeAll()
                reported.removeAll()
            }
        }
        previous = (sample.time, sample.refreshInterval)
        return LoadAlert.allCases.filter { alert in
            guard alert.isHigh(sample) else {
                started[alert] = nil
                reported.remove(alert)
                return false
            }
            let start = started[alert, default: sample.time]
            started[alert] = start
            return sample.time - start >= Self.duration && reported.insert(alert).inserted
        }
    }
}

@MainActor
@Observable
final class LoadAlerts {
    private let center = UNUserNotificationCenter.current()
    private var rule = SustainedLoad()
    private(set) var enabled = UserDefaults.standard.bool(forKey: AppPreferenceKey.sustainedLoadAlerts)
    private(set) var authorizing = false
    private(set) var errorMessage: String?

    func setEnabled(_ value: Bool) async {
        errorMessage = nil
        if value {
            authorizing = true
            defer { authorizing = false }
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                    errorMessage = "请在系统设置的「通知」中允许 MacVitals。"
                    disable()
                    return
                }
                rule = SustainedLoad()
                enabled = true
                UserDefaults.standard.set(true, forKey: AppPreferenceKey.sustainedLoadAlerts)
            } catch {
                errorMessage = "暂时无法开启通知。"
                disable()
            }
        } else {
            disable()
        }
    }

    private func disable() {
        enabled = false
        rule = SustainedLoad()
        UserDefaults.standard.set(false, forKey: AppPreferenceKey.sustainedLoadAlerts)
    }

    func consume(_ sample: TelemetrySample) {
        guard enabled else { return }
        let alerts = rule.update(sample)
        guard !alerts.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "MacVitals 持续高负载"
        content.body = alerts.map { $0.message }.joined(separator: "，") + "，已持续 30 秒。"
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in self?.errorMessage = "通知发送失败，请检查系统通知设置。" }
        }
    }
}
