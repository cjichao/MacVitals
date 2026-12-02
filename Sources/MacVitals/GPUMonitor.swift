import Foundation
import IOKit
import Metal

struct GPUReading {
    let name: String
    let coreCount: Int?
    let fraction: Double?
    let memoryUsed: UInt64?
    let usesUnifiedMemory: Bool?
    var rendererFraction: Double? = nil
    var tilerFraction: Double? = nil
}

struct GPUMonitor {
    private let defaultDevice = MTLCreateSystemDefaultDevice()

    func sample() -> GPUReading? {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
            == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var preferred: GPUReading?
            var firstReporting: GPUReading?
            var service = IOIteratorNext(iterator)
            while service != IO_OBJECT_NULL {
                var registryID: UInt64 = 0
                let isDefault = IORegistryEntryGetRegistryEntryID(service, &registryID) == KERN_SUCCESS
                    && registryID == defaultDevice?.registryID
                let reading = read(service, device: isDefault ? defaultDevice : nil)
                if isDefault { preferred = reading }
                if firstReporting == nil, reading?.fraction != nil {
                    firstReporting = reading
                }
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            if preferred?.fraction != nil { return preferred }
            if let reading = firstReporting ?? preferred { return reading }
        }

        guard let defaultDevice else { return nil }
        return GPUReading(name: defaultDevice.name, coreCount: nil, fraction: nil,
                          memoryUsed: nil, usesUnifiedMemory: defaultDevice.hasUnifiedMemory)
    }

    private func read(_ service: io_service_t, device: (any MTLDevice)?) -> GPUReading? {
        let stats = property("PerformanceStatistics", of: service) as? [String: Any]
        func utilization(_ key: String) -> Double? {
            guard let percent = (stats?[key] as? NSNumber)?.doubleValue,
                  (0...100).contains(percent) else { return nil }
            return percent / 100
        }
        let deviceUtilization = utilization("Device Utilization %")
        let memory = stats?["In use system memory"] as? NSNumber
        let cores = (property("gpu-core-count", of: service) as? NSNumber)?.intValue

        let model = property("model", of: service)
        let name: String
        if let model = model as? String {
            name = model
        } else if let bytes = model as? Data, let decoded = String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) {
            name = decoded
        } else if let device {
            name = device.name
        } else {
            guard deviceUtilization != nil else { return nil }
            name = "图形处理器"
        }

        return GPUReading(
            name: name,
            coreCount: cores.flatMap { $0 > 0 ? $0 : nil },
            fraction: deviceUtilization,
            memoryUsed: memory.flatMap { $0.int64Value >= 0 ? $0.uint64Value : nil },
            usesUnifiedMemory: device?.hasUnifiedMemory ?? (name.hasPrefix("Apple ") ? true : nil),
            rendererFraction: utilization("Renderer Utilization %"),
            tilerFraction: utilization("Tiler Utilization %")
        )
    }

    private func property(_ name: String, of service: io_service_t) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(service, name as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }
}
