import Foundation

enum ReadingFormat {
    static func wholePercent(_ fraction: Double?) -> Int? {
        fraction.map { Int(($0 * 100).rounded()) }
    }

    static func percent(_ fraction: Double?) -> String {
        wholePercent(fraction).map { "\($0)%" } ?? "—"
    }

    static func memory(_ bytes: UInt64?, precision: Int = 1, showUnit: Bool = true) -> String {
        guard let bytes else { return "—" }
        let value = (Double(bytes) / gibibyte).formatted(.number.precision(.fractionLength(0...precision)))
        return showUnit ? "\(value) GiB" : value
    }

    static func processMemory(_ bytes: UInt64?, mibPrecision: Int, gibPrecision: Int = 1) -> String {
        guard let bytes else { return "—" }
        if bytes >= UInt64(gibibyte) { return memory(bytes, precision: gibPrecision) }
        let value = (Double(bytes) / mebibyte).formatted(.number.precision(.fractionLength(0...mibPrecision)))
        return "\(value) MiB"
    }

    private static let mebibyte = 1_048_576.0
    private static let gibibyte = 1_073_741_824.0
}
