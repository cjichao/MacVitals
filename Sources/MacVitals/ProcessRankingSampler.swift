import Darwin
import Foundation

private struct ProcessSnapshot {
    let time: UInt64
    let uptime: TimeInterval
    let recordedAt: Date
    let counters: [pid_t: ProcessCounters]

    static func sample() -> Self? {
        let bytesNeeded = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bytesNeeded > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(bytesNeeded) / MemoryLayout<pid_t>.stride + 128)
        let bytesRead = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, $0.baseAddress, Int32($0.count))
        }
        guard bytesRead > 0 else { return nil }

        let time = mach_absolute_time()
        let uptime = ProcessInfo.processInfo.systemUptime
        let recordedAt = Date()
        var counters: [pid_t: ProcessCounters] = [:]
        counters.reserveCapacity(Int(bytesRead) / MemoryLayout<pid_t>.stride)
        for pid in pids.prefix(Int(bytesRead) / MemoryLayout<pid_t>.stride) where pid > 0 {
            guard !Task.isCancelled else { return nil }
            if let usage = ProcessCounters.read(pid: pid) {
                counters[pid] = usage
            }
        }
        return Self(time: time, uptime: uptime, recordedAt: recordedAt, counters: counters)
    }
}

enum ProcessRankingMetric: Sendable {
    case cpu, memory
}

enum ProcessRankingResult: Sendable {
    case warmingUp, unavailable, ready([ProcessGroup])
}

actor ProcessRankingSampler {
    private struct ProcessIdentity {
        let started: UInt64
        let name: String
        let applicationPath: String?
    }

    private var previousCPU: ProcessSnapshot?
    private var previousHistoryCPU: (snapshot: ProcessSnapshot, interval: TimeInterval)?
    private var memoryHistory = ApplicationMemoryHistory()
    private var identities: [pid_t: ProcessIdentity] = [:]
    private var applicationNames: [String: String] = [:]
    private var nextMetadataRefresh: TimeInterval = 0

    func refresh(_ metric: ProcessRankingMetric) -> ProcessRankingResult {
        guard !Task.isCancelled, let current = ProcessSnapshot.sample() else {
            previousCPU = nil
            return .unavailable
        }
        let previous = previousCPU
        if metric == .cpu {
            previousCPU = current
            guard let previous, current.time > previous.time else { return .warmingUp }
        }

        refreshMetadata(for: current)
        var groups: [String: ProcessGroup] = [:]
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        var nameBuffer = [CChar](repeating: 0, count: 256)
        for (pid, counters) in current.counters {
            guard !Task.isCancelled else { return .unavailable }
            let value: Double
            switch metric {
            case .cpu:
                guard let previous, let cpu = cpuUsage(counters, pid: pid, between: previous, and: current) else { continue }
                value = cpu
            case .memory:
                value = Double(counters.memory)
            }

            let identity = identity(for: pid, started: counters.started, pathBuffer: &pathBuffer, nameBuffer: &nameBuffer)
            let isApplication = identity.applicationPath != nil
            guard value > 0 || isApplication else { continue }
            let id = identity.applicationPath ?? "pid:\(pid)-\(counters.started)"
            if groups[id] == nil {
                groups[id] = ProcessGroup(id: id, name: identity.name, isApplication: isApplication)
            }
            groups[id]?.value += value
            groups[id]?.processCount += 1
            if metric == .cpu && isApplication {
                groups[id]?.processes.append(ProcessShare(id: pid, name: identity.name, value: value))
            }
        }

        return .ready(groups.values.compactMap { group in
            guard group.value > 0 else { return nil }
            var group = group
            if group.isApplication {
                group.name = applicationName(at: group.id)
            }
            return group
        }.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.id < $1.id
        })
    }

    func recordHistory(interval: TimeInterval) -> HistoricalProcessRanking? {
        guard !Task.isCancelled else { return nil }
        guard let current = ProcessSnapshot.sample(), !current.counters.isEmpty else {
            if !Task.isCancelled { previousHistoryCPU = nil }
            return nil
        }

        let previous = previousHistoryCPU.flatMap { reading -> ProcessSnapshot? in
            let elapsed = current.uptime - reading.snapshot.uptime
            let maximumGap = max(interval, reading.interval) + HistoricalProcessRanking.timingAllowance
            return elapsed > 0 && elapsed <= maximumGap ? reading.snapshot : nil
        }
        refreshMetadata(for: current)
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        var nameBuffer = [CChar](repeating: 0, count: 256)
        var cpuByApp: [String: Double] = [:]
        var memoryByApp: [String: UInt64] = [:]
        for (pid, counters) in current.counters {
            guard !Task.isCancelled else { return nil }
            let process = identity(for: pid, started: counters.started, pathBuffer: &pathBuffer, nameBuffer: &nameBuffer)
            guard let app = process.applicationPath else { continue }
            memoryByApp[app, default: 0] += counters.memory
            if let previous, let cpu = cpuUsage(counters, pid: pid, between: previous, and: current), cpu > 0 {
                cpuByApp[app, default: 0] += cpu
            }
        }

        previousHistoryCPU = (current, interval)
        let growth = memoryHistory.record(memoryByApp, at: current.uptime, interval: interval)
        return HistoricalProcessRanking(time: current.uptime, recordedAt: current.recordedAt, interval: interval,
                                        cpu: previous == nil ? nil : topApplications(cpuByApp),
                                        memoryGrowth: growth.map { topApplications($0) })
    }

    private func cpuUsage(_ counters: ProcessCounters, pid: pid_t,
                          between previous: ProcessSnapshot, and current: ProcessSnapshot) -> Double? {
        guard current.time > previous.time, let old = previous.counters[pid], old.started == counters.started,
              counters.cpuTime >= old.cpuTime else { return nil }
        // Darwin's process CPU counters and this interval are both in Mach ticks.
        return Double(counters.cpuTime - old.cpuTime) / Double(current.time - previous.time)
    }

    private func topApplications<Value: Comparable & Sendable>(_ totals: [String: Value]) -> [RankedApplication<Value>] {
        totals.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }.prefix(3).map {
            RankedApplication(id: $0.key, name: applicationName(at: $0.key), value: $0.value)
        }
    }

    private func refreshMetadata(for snapshot: ProcessSnapshot) {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextMetadataRefresh {
            // A process can replace its executable without changing PID or start time.
            identities.removeAll(keepingCapacity: true)
            applicationNames.removeAll(keepingCapacity: true)
            nextMetadataRefresh = now + 60
        } else {
            let expired = identities.compactMap { pid, identity in
                snapshot.counters[pid]?.started == identity.started ? nil : pid
            }
            for pid in expired { identities.removeValue(forKey: pid) }
        }
    }

    private func identity(for pid: pid_t, started: UInt64, pathBuffer: inout [CChar],
                          nameBuffer: inout [CChar]) -> ProcessIdentity {
        if let identity = identities[pid] { return identity }
        let path = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0
            ? String(cString: pathBuffer) : nil
        let name: String
        if let path {
            name = URL(fileURLWithPath: path).lastPathComponent
        } else if proc_name(pid, &nameBuffer, UInt32(nameBuffer.count)) > 0 {
            name = String(cString: nameBuffer)
        } else {
            name = "PID \(pid)"
        }
        let identity = ProcessIdentity(started: started, name: name, applicationPath: path.flatMap(applicationBundle))
        identities[pid] = identity
        return identity
    }

    private func applicationName(at path: String) -> String {
        if let cached = applicationNames[path] { return cached }
        let url = URL(fileURLWithPath: path)
        let name = (Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        applicationNames[path] = name
        return name
    }

    // Helper executables inside nested bundles belong to the outer application.
    private func applicationBundle(_ path: String) -> String? {
        guard let bundle = path.range(of: ".app/Contents/", options: .caseInsensitive) else { return nil }
        let end = path.index(bundle.lowerBound, offsetBy: ".app".count)
        return String(path[..<end])
    }
}

struct ProcessGroup: Identifiable, Sendable {
    let id: String
    var name: String
    let isApplication: Bool
    var value: Double = 0
    var processCount = 0
    var processes: [ProcessShare] = []
}

struct ProcessShare: Identifiable, Sendable {
    let id: pid_t
    let name: String
    let value: Double
}
