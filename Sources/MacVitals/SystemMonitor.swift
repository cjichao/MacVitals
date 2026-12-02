import Darwin
import Foundation
import Observation

struct MemoryReading {
    let total: UInt64
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let cached: UInt64
    let swap: SwapReading?
    let pressure: MemoryPressure?

    var used: UInt64 { min(app + wired + compressed, total) }
    var fraction: Double { Double(used) / Double(total) }
}

struct SwapReading {
    let used: UInt64
    let allocated: UInt64
}

// The sysctl exports the same values as the Dispatch memory pressure flags.
enum MemoryPressure: UInt32 {
    case normal = 1
    case warning = 2
    case critical = 4
}

enum RefreshInterval: Int, CaseIterable {
    case second = 1
    case fiveSeconds = 5
    case tenSeconds = 10

    var label: String { rawValue == 1 ? "每秒更新" : "每 \(rawValue) 秒更新" }
    var rankingSeconds: Int { max(2, rawValue) }
    var maximumGap: TimeInterval { Double(rawValue) + 1.5 }
}

struct TelemetrySample {
    let time: TimeInterval
    let recordedAt = Date()
    let cpu: Double?
    let gpu: GPUReading?
    let memory: MemoryReading?
    let cores: [Double?]
    var refreshInterval: RefreshInterval = .second
}

struct SystemSampler {
    let coreCount = ProcessInfo.processInfo.activeProcessorCount
    let memoryCapacity = ProcessInfo.processInfo.physicalMemory
    private let pageSize = UInt64(sysconf(_SC_PAGESIZE))
    private var lastCPU: [CPUTicks] = []
    private let host = mach_host_self()
    private let gpu = GPUMonitor()

    mutating func sample(refreshInterval: RefreshInterval = .second) -> TelemetrySample {
        let cpu = readCPU()
        return TelemetrySample(
            time: ProcessInfo.processInfo.systemUptime,
            cpu: cpu.total, gpu: gpu.sample(), memory: readMemory(), cores: cpu.cores,
            refreshInterval: refreshInterval
        )
    }

    private mutating func readCPU() -> (total: Double?, cores: [Double?]) {
        let current = readCPUTicks()
        let previous = lastCPU
        lastCPU = current

        guard current.count == previous.count else {
            return (nil, Array(repeating: nil, count: current.count))
        }

        var totalBusy: UInt64 = 0
        var totalTicks: UInt64 = 0
        let cores: [Double?] = zip(current, previous).map { now, old in
            let busy = UInt64(now.user &- old.user) + UInt64(now.system &- old.system)
                + UInt64(now.nice &- old.nice)
            let ticks = busy + UInt64(now.idle &- old.idle)
            totalBusy += busy
            totalTicks += ticks
            return ticks > 0 ? Double(busy) / Double(ticks) : nil
        }
        return (totalTicks > 0 ? Double(totalBusy) / Double(totalTicks) : nil, cores)
    }

    private func readCPUTicks() -> [CPUTicks] {
        var processorCount: natural_t = 0
        var words: processor_info_array_t?
        var wordCount: mach_msg_type_number_t = 0
        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processorCount, &words, &wordCount)
        guard result == KERN_SUCCESS, let words else { return [] }

        // Mach allocates this buffer for the calling task on every successful read.
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: words)),
                          vm_size_t(wordCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        guard Int(processorCount) <= Int(wordCount) / states else { return [] }
        return (0..<Int(processorCount)).map { index in
            let base = words.advanced(by: index * states)
            return CPUTicks(
                user: UInt32(bitPattern: base[Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: base[Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: base[Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: base[Int(CPU_STATE_NICE)])
            )
        }
    }

    private func readMemory() -> MemoryReading? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, memoryCapacity > 0 else { return nil }

        // Internal resident pages minus purgeable pages estimate App Memory.
        // The compressor count measures physical RAM occupied by compressed data.
        let appPages = UInt64(max(0, Int64(info.internal_page_count) - Int64(info.purgeable_count)))
        return MemoryReading(
            total: memoryCapacity,
            app: appPages * pageSize,
            wired: UInt64(info.wire_count) * pageSize,
            compressed: UInt64(info.compressor_page_count) * pageSize,
            cached: (UInt64(info.external_page_count) + UInt64(info.purgeable_count)) * pageSize,
            swap: readSwap(),
            pressure: readMemoryPressure()
        )
    }

    private func readSwap() -> SwapReading? {
        var info = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &info, &size, nil, 0) == 0,
              size == MemoryLayout<xsw_usage>.size else { return nil }
        return SwapReading(used: info.xsu_used, allocated: info.xsu_total)
    }

    private func readMemoryPressure() -> MemoryPressure? {
        var value: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &value, &size, nil, 0) == 0,
              size == MemoryLayout<UInt32>.size else { return nil }
        return MemoryPressure(rawValue: value)
    }
}

private struct CPUTicks {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32
}

@MainActor
@Observable
final class SystemMonitor {
    @ObservationIgnored private var sampler = SystemSampler()
    @ObservationIgnored private var networkSampler = NetworkSampler()
    @ObservationIgnored private let appUsageSampler = AppUsageSampler()
    @ObservationIgnored private let processHistorySampler = ProcessRankingSampler()
    @ObservationIgnored private var nextPowerRefresh: TimeInterval = 0
    private(set) var samples: [TelemetrySample] = []
    private(set) var processHistory: [HistoricalProcessRanking] = []
    private(set) var networkSpeed: NetworkSpeed?
    private(set) var networkInterface: NetworkInterface?
    private(set) var powerStatus: PowerStatus?
    private(set) var appUsage: AppUsage?
    private(set) var refreshInterval: RefreshInterval

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: AppPreferenceKey.refreshInterval)) ?? .second
    }

    @ObservationIgnored private let defaults: UserDefaults

    var latest: TelemetrySample? { samples.last }
    var coreCount: Int { sampler.coreCount }

    func setRefreshInterval(_ interval: RefreshInterval) {
        refreshInterval = interval
        defaults.set(interval.rawValue, forKey: AppPreferenceKey.refreshInterval)
    }

    func run(alerts: LoadAlerts) async {
        let interval = refreshInterval
        let initialDelay = latest.map { sample in
            Double(interval.rawValue) - (ProcessInfo.processInfo.systemUptime - sample.time)
        } ?? 0
        var schedule = SamplingSchedule(seconds: interval.rawValue, initialDelay: initialDelay)
        while true {
            do {
                try await schedule.waitUntilNextSample()
            } catch {
                return
            }
            let maximumGap = max(latest?.refreshInterval.maximumGap ?? 0, interval.maximumGap)
            let sample = sampler.sample(refreshInterval: interval)
            samples = Array(samples.drop(while: { sample.time - $0.time > 900 })) + [sample]
            networkSpeed = networkSampler.sample(at: sample.time, maximumGap: maximumGap)
            if networkInterface != networkSampler.interface { networkInterface = networkSampler.interface }
            let usage = appUsageSampler.sample(at: sample.time)
            if appUsage != usage { appUsage = usage }
            if sample.time >= nextPowerRefresh {
                let power = PowerStatus.read()
                if powerStatus != power { powerStatus = power }
                nextPowerRefresh = sample.time + 5
            }
            alerts.consume(sample)
            schedule.advance()
        }
    }

    func runProcessHistory() async {
        let seconds = refreshInterval.rankingSeconds
        let delay = processHistory.last.map { Double(seconds) - (ProcessInfo.processInfo.systemUptime - $0.time) } ?? 0
        var schedule = SamplingSchedule(seconds: seconds, initialDelay: delay)
        while !Task.isCancelled {
            do {
                try await schedule.waitUntilNextSample()
            } catch {
                return
            }
            let ranking = await processHistorySampler.recordHistory(interval: Double(seconds))
            guard !Task.isCancelled else { return }
            let now = ranking?.time ?? ProcessInfo.processInfo.systemUptime
            // Preserve a ranking just before the oldest possible trend point.
            let cutoff = now - 900 - Double(RefreshInterval.tenSeconds.rankingSeconds)
                - HistoricalProcessRanking.timingAllowance
            processHistory.removeAll { $0.time < cutoff }
            if let ranking { processHistory.append(ranking) }
            schedule.advance()
        }
    }
}
