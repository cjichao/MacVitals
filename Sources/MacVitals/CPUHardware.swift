import Darwin
import Foundation
import IOKit

struct CPUHardware {
    static let current = CPUHardware()

    let model: String?
    let physicalCores: Int?
    let performanceCores: Int?
    let efficiencyCores: Int?
    let frequency: Frequency?

    struct Frequency {
        let label: String
        let value: String
    }

    private init() {
        model = Self.sysctlString("machdep.cpu.brand_string")
        physicalCores = Self.sysctlNumber("hw.physicalcpu").map(Int.init)
        var performance: Int?
        var efficiency: Int?
        for level in 0..<min(8, Self.sysctlNumber("hw.nperflevels") ?? 0) {
            let prefix = "hw.perflevel\(level)"
            guard let name = Self.sysctlString("\(prefix).name"),
                  let count = Self.sysctlNumber("\(prefix).physicalcpu") else { continue }
            switch name.lowercased() {
            case "performance": performance = Int(count)
            case "efficiency": efficiency = Int(count)
            default: break
            }
        }
        if let performance, let efficiency {
            performanceCores = performance
            efficiencyCores = efficiency
        } else {
            let clusters = Self.appleCoreCounts()
            performanceCores = clusters?.performance
            efficiencyCores = clusters?.efficiency
        }

        if let peak = Self.sysctlNumber("hw.cpufrequency_max"), peak > 0 {
            frequency = Frequency(label: "最高频率", value: Self.gigahertz(Double(peak)) + " GHz")
        } else if let clusterSpeeds = Self.appleClusterSpeeds() {
            frequency = Frequency(label: "最高频率", value: clusterSpeeds)
        } else if let nominal = Self.sysctlNumber("hw.cpufrequency"), nominal > 0 {
            frequency = Frequency(label: "标称频率", value: Self.gigahertz(Double(nominal)) + " GHz")
        } else {
            frequency = nil
        }
    }

    func topology(logicalCores: Int) -> String {
        if let performanceCores, let efficiencyCores {
            return "\(performanceCores) 性能核 · \(efficiencyCores) 能效核"
        }
        if let physicalCores, physicalCores != logicalCores {
            return "\(physicalCores) 物理核 · \(logicalCores) 逻辑核"
        }
        return "\(logicalCores) 逻辑核"
    }

    private static func appleCoreCounts() -> (performance: Int, efficiency: Int)? {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(cpus) }

        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var performance = 0
        var efficiency = 0
        var entry = IOIteratorNext(iterator)
        while entry != IO_OBJECT_NULL {
            switch registryData(entry, "cluster-type")?.first {
            case 0x50: performance += 1 // P
            case 0x45: efficiency += 1 // E
            default: break
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        guard performance > 0, efficiency > 0,
              performance + efficiency == ProcessInfo.processInfo.processorCount else { return nil }
        return (performance, efficiency)
    }

    private static func appleClusterSpeeds() -> String? {
        let pmgr = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/arm-io/pmgr")
        guard pmgr != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(pmgr) }

        // Read named CPU domains from the firmware. Other domains include the GPU and ANE.
        let domainSize = 28
        guard let domains = registryData(pmgr, "perf-domains"),
              domains.count.isMultiple(of: domainSize) else { return nil }
        var peaks: [String: Double] = [:]
        for offset in stride(from: 0, to: domains.count, by: domainSize) {
            let name = String(decoding: domains[(offset + 12)..<(offset + 16)], as: UTF8.self)
            guard name == "PCPU" || name == "ECPU" else { continue }
            let index = domains[offset]
            guard let table = registryData(pmgr, "voltage-states\(index)-sram"),
                  let peak = peakFrequency(in: table) else { continue }
            peaks[name] = max(peaks[name] ?? 0, peak)
        }

        let parts = [("性能核", "PCPU"), ("能效核", "ECPU")].compactMap { label, name in
            peaks[name].map { "\(label) \(gigahertz($0)) GHz" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func registryData(_ entry: io_registry_entry_t, _ name: String) -> Data? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data
    }

    private static func peakFrequency(in table: Data) -> Double? {
        let recordSize = 8
        guard table.count >= recordSize, table.count.isMultiple(of: recordSize) else { return nil }
        // Each state stores a little-endian frequency followed by a voltage.
        let maximum = table.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: recordSize).map { offset in
                UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }.max() ?? 0
        }
        let hertz = Double(maximum) * (maximum < 10_000_000 ? 1_000 : 1)
        return (300_000_000...8_000_000_000).contains(hertz) ? hertz : nil
    }

    private static func gigahertz(_ hertz: Double) -> String {
        (hertz / 1_000_000_000).formatted(.number.precision(.fractionLength(2)))
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlNumber(_ name: String) -> UInt64? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return nil }
        if size == MemoryLayout<UInt32>.size {
            var value: UInt32 = 0
            return sysctlbyname(name, &value, &size, nil, 0) == 0 ? UInt64(value) : nil
        }
        if size == MemoryLayout<UInt64>.size {
            var value: UInt64 = 0
            return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
        }
        return nil
    }
}
