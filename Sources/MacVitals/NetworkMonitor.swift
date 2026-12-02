import Darwin
import Foundation
import SystemConfiguration

struct NetworkSpeed {
    let download: Double
    let upload: Double

    static func formatted(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return "—" }
        if bytesPerSecond >= 1_000_000_000 {
            return (bytesPerSecond / 1_000_000_000).formatted(.number.precision(.fractionLength(1))) + " GB/s"
        }
        if bytesPerSecond >= 1_000_000 {
            return (bytesPerSecond / 1_000_000).formatted(.number.precision(.fractionLength(1))) + " MB/s"
        }
        if bytesPerSecond >= 1_000 {
            return (bytesPerSecond / 1_000).formatted(.number.precision(.fractionLength(1))) + " KB/s"
        }
        return bytesPerSecond.formatted(.number.precision(.fractionLength(0))) + " B/s"
    }
}

struct NetworkInterface: Equatable {
    let name: String
    let kind: Kind

    enum Kind {
        case wifi, ethernet, bluetooth, tunnel, other

        var title: String {
            switch self {
            case .wifi: "Wi-Fi"
            case .ethernet: "以太网"
            case .bluetooth: "蓝牙"
            case .tunnel: "隧道"
            case .other: "主接口"
            }
        }

        var symbol: String {
            switch self {
            case .wifi: "wifi"
            case .ethernet: "cable.connector"
            case .bluetooth: "antenna.radiowaves.left.and.right"
            case .tunnel: "lock.shield"
            case .other: "globe"
            }
        }
    }

    init(name: String) {
        self.name = name
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") {
            kind = .tunnel
            return
        }

        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let interface = interfaces.first { (SCNetworkInterfaceGetBSDName($0) as String?) == name }
        let wifiType = kSCNetworkInterfaceTypeIEEE80211 as String
        let ethernetType = kSCNetworkInterfaceTypeEthernet as String
        let bluetoothType = kSCNetworkInterfaceTypeBluetooth as String
        switch interface.flatMap({ SCNetworkInterfaceGetInterfaceType($0) as String? }) {
        case wifiType: kind = .wifi
        case ethernetType: kind = .ethernet
        case bluetoothType: kind = .bluetooth
        default: kind = .other
        }
    }
}

struct NetworkSampler {
    private struct Counters {
        let interface: String
        let time: TimeInterval
        let received: UInt64
        let sent: UInt64
    }

    private let store = SCDynamicStoreCreate(nil, "MacVitals" as CFString, nil, nil)
    private var previous: Counters?
    private(set) var interface: NetworkInterface?

    mutating func sample(at time: TimeInterval, maximumGap: TimeInterval) -> NetworkSpeed? {
        let reading = counters(at: time)
        let name = reading.name
        if interface?.name != name {
            interface = name.map { NetworkInterface(name: $0) }
        }
        let current = reading.value
        defer { previous = current }

        guard let current, let previous, current.interface == previous.interface,
              current.received >= previous.received, current.sent >= previous.sent else { return nil }
        let elapsed = current.time - previous.time
        guard elapsed > 0, elapsed <= maximumGap else { return nil }
        return NetworkSpeed(
            download: Double(current.received - previous.received) / elapsed,
            upload: Double(current.sent - previous.sent) / elapsed
        )
    }

    private func counters(at time: TimeInterval) -> (name: String?, value: Counters?) {
        guard let store else { return (nil, nil) }
        let keys = ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"]
        var fallback: String?
        for key in keys {
            guard let state = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                  let name = state[kSCDynamicStorePropNetPrimaryInterface as String] as? String,
                  !name.isEmpty, name != fallback else { continue }
            if let value = interfaceCounters(name, at: time) { return (name, value) }
            if fallback == nil { fallback = name }
        }
        return (fallback, nil)
    }

    private func interfaceCounters(_ name: String, at time: TimeInterval) -> Counters? {
        let index = if_nametoindex(name)
        guard index > 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var info = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0,
              size >= MemoryLayout<ifmibdata>.size else { return nil }
        return Counters(interface: name, time: time,
                        received: info.ifmd_data.ifi_ibytes, sent: info.ifmd_data.ifi_obytes)
    }
}
