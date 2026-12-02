import Darwin
import Foundation
import IOKit

struct AppUsage: Equatable {
    let cpu: Double?
    let gpu: Double?
    let memory: UInt64?
}

final class AppUsageSampler {
    private let pid = getpid()
    private let gpu = AppGPUTime()
    private var previousCPU: (time: UInt64, ticks: UInt64)?

    func sample(at uptime: TimeInterval) -> AppUsage {
        let time = mach_absolute_time()
        let usage = ProcessCounters.read(pid: pid)
        let previous = previousCPU
        previousCPU = usage.map { (time, $0.cpuTime) }
        let cpu: Double?
        if let usage, let previous, time > previous.time, usage.cpuTime >= previous.ticks {
            cpu = Double(usage.cpuTime - previous.ticks) / Double(time - previous.time)
        } else {
            cpu = nil
        }
        return AppUsage(cpu: cpu, gpu: gpu.sample(at: uptime), memory: usage?.memory)
    }
}

// Apple Silicon drivers can expose nanoseconds of GPU time on a process's GPU clients.
private final class AppGPUTime {
    private let creatorPrefix = "pid \(getpid()),"
    private var clients: [UInt64: io_registry_entry_t] = [:]
    private var nextDiscovery = -Double.infinity
    private var previous: (time: TimeInterval, times: [UInt64: UInt64])?

    deinit { clients.values.forEach { IOObjectRelease($0) } }

    func sample(at uptime: TimeInterval) -> Double? {
        if uptime >= nextDiscovery {
            discoverClients()
            nextDiscovery = uptime + (clients.isEmpty ? 10 : 30)
        }
        var times: [UInt64: UInt64] = [:]
        for (id, client) in clients {
            guard let records = property("AppUsage", of: client) as? [[String: Any]] else { continue }
            let counters = records.compactMap { ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value }
            if !counters.isEmpty { times[id] = counters.reduce(0, +) }
        }
        defer { previous = (uptime, times) }
        guard let previous, uptime > previous.time, !times.isEmpty else { return nil }
        var delta = 0.0
        for (id, time) in times {
            guard let old = previous.times[id], time >= old else { return nil }
            delta += Double(time - old)
        }
        return min(1, delta / ((uptime - previous.time) * 1_000_000_000))
    }

    private func discoverClients() {
        var services: io_iterator_t = IO_OBJECT_NULL
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &services)
                == KERN_SUCCESS else { return }
        defer { IOObjectRelease(services) }

        var found: [UInt64: io_registry_entry_t] = [:]
        while case let service = IOIteratorNext(services), service != IO_OBJECT_NULL {
            defer { IOObjectRelease(service) }
            var children: io_iterator_t = IO_OBJECT_NULL
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(children) }
            while case let child = IOIteratorNext(children), child != IO_OBJECT_NULL {
                var id: UInt64 = 0
                if (property("IOUserClientCreator", of: child) as? String)?.hasPrefix(creatorPrefix) == true,
                   IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS, found[id] == nil {
                    found[id] = child
                } else {
                    IOObjectRelease(child)
                }
            }
        }
        clients.values.forEach { IOObjectRelease($0) }
        clients = found
    }

    private func property(_ name: String, of entry: io_registry_entry_t) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
