import Foundation
import IOKit.ps

struct PowerStatus: Equatable {
    let battery: Battery?
    let lowPowerMode: Bool
    let thermalState: ProcessInfo.ThermalState

    static func read() -> Self {
        let process = ProcessInfo.processInfo
        return Self(battery: Battery.read(), lowPowerMode: process.isLowPowerModeEnabled,
                    thermalState: process.thermalState)
    }
}

struct Battery: Equatable {
    enum Supply {
        case battery, charging, externalPower, unknown
    }

    let percent: Int?
    let supply: Supply

    static func read() -> Self? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [AnyObject] else { return nil }

        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  values[kIOPSIsPresentKey] as? Bool != false else { continue }

            let percent: Int?
            if let current = values[kIOPSCurrentCapacityKey] as? Int,
               let maximum = values[kIOPSMaxCapacityKey] as? Int, maximum > 0, (0...maximum).contains(current) {
                percent = Int((Double(current) / Double(maximum) * 100).rounded())
            } else {
                percent = nil
            }

            let supply: Supply
            if values[kIOPSIsChargingKey] as? Bool == true {
                supply = .charging
            } else {
                switch values[kIOPSPowerSourceStateKey] as? String {
                case kIOPSACPowerValue: supply = .externalPower
                case kIOPSBatteryPowerValue: supply = .battery
                default: supply = .unknown
                }
            }
            return Self(percent: percent, supply: supply)
        }
        return nil
    }
}
