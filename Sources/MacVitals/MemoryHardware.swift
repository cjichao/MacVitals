import Foundation

struct MemoryHardware: Sendable {
    static let current = MemoryHardware()

    let type: String?
    let manufacturer: String?
    let rate: String?
    let peakBandwidth: String?
    let unified: Bool

    private init() {
        let processor = CPUHardware.current.model
        unified = processor?.hasPrefix("Apple ") == true
        // Published specification for this chip: https://support.apple.com/en-us/125405
        peakBandwidth = processor == "Apple M5" ? "153 GB/s" : nil

        let records = SystemProfile.records(in: .memory, detail: .full)
        type = Self.reportedValues("dimm_type", in: records)
        manufacturer = Self.reportedValues("dimm_manufacturer", in: records)
        rate = Self.reportedValues("dimm_speed", in: records)
    }

    private static func reportedValues(_ key: String, in records: [[String: Any]]) -> String? {
        let usable = Set(profileValues(key, in: records).filter {
            !$0.isEmpty && !$0.lowercased().contains("unknown")
        })
        return usable.isEmpty ? nil : usable.sorted().joined(separator: " / ")
    }

    private static func profileValues(_ key: String, in records: [[String: Any]]) -> [String] {
        records.flatMap { record in
            let value = (record[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let direct = value.map { [$0] } ?? []
            let children = record["_items"] as? [[String: Any]] ?? []
            return direct + profileValues(key, in: children)
        }
    }
}
