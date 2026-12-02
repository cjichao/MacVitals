import SwiftUI

struct TitleBarReadouts: View {
    let monitor: SystemMonitor

    var body: some View {
        HStack(spacing: 8) {
            TitleBarNetworkReadout(monitor: monitor)
            TitleBarPowerReadout(monitor: monitor)
            AppUsageReadout(monitor: monitor)
        }
        .labelStyle(.titleAndIcon)
    }
}

private struct AppUsageReadout: View {
    let monitor: SystemMonitor
    @Environment(\.colorScheme) private var colorScheme

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        let usage = monitor.appUsage
        HStack(spacing: 7) {
            Text("本 App")
                .foregroundStyle(palette.secondary)
                .fixedSize()
            readout("CPU", percentage(usage?.cpu), color: palette.cpu, width: 48)
                .help("MacVitals 进程的 CPU 占用，100% 相当于一个逻辑核心满载。")
            ReadoutDivider(color: palette.line)
            readout("GPU", percentage(usage?.gpu), color: palette.gpu, width: 43)
                .help("按驱动报告的 MacVitals 进程 GPU 时间估算。系统未提供读数时显示为「—」。")
            ReadoutDivider(color: palette.line)
            readout("内存", ReadingFormat.processMemory(usage?.memory, mibPrecision: 0), color: palette.memory, width: 58)
                .help("MacVitals 进程的物理内存占用。")
        }
        .font(.system(size: 11, weight: .semibold))
        .toolbarReadout(palette)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("MacVitals 资源占用")
    }

    private func readout(_ label: String, _ value: String, color: Color, width: CGFloat) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .foregroundStyle(color)
                .fixedSize()
            Text(value)
                .foregroundStyle(palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: width, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private func percentage(_ value: Double?) -> String {
        value?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
    }

}

private struct TitleBarNetworkReadout: View {
    let monitor: SystemMonitor
    @Environment(\.colorScheme) private var colorScheme

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        let speed = monitor.networkSpeed
        let interface = monitor.networkInterface
        let kind = interface?.kind
        HStack(spacing: 6) {
            Label(kind?.title ?? (monitor.latest == nil ? "网速" : "无主接口"), systemImage: kind?.symbol ?? "globe")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.secondary)
                .fixedSize()
            ReadoutDivider(color: palette.line)
            rate("arrow.down", NetworkSpeed.formatted(speed?.download), label: "下载", color: palette.cpu)
            ReadoutDivider(color: palette.line)
            rate("arrow.up", NetworkSpeed.formatted(speed?.upload), label: "上传", color: palette.gpu)
        }
        .toolbarReadout(palette)
        .help(interface.map { "实时网速 · \($0.kind.title) · \($0.name)" } ?? "等待 macOS 报告主网络接口")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("实时网速")
    }

    private func rate(_ icon: String, _ value: String, label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(width: 70)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

private struct TitleBarPowerReadout: View {
    let monitor: SystemMonitor
    @Environment(\.colorScheme) private var colorScheme

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        if let power = monitor.powerStatus {
            let thermal = thermalWarning(for: power.thermalState)
            if power.battery != nil || power.lowPowerMode || thermal != nil {
                HStack(spacing: 7) {
                    if let battery = power.battery {
                        batteryBadge(battery)
                    }
                    if power.lowPowerMode {
                        if power.battery != nil { ReadoutDivider(color: palette.line) }
                        Label("低电量模式", systemImage: "leaf")
                            .foregroundStyle(palette.warning)
                    }
                    if let thermal {
                        if power.battery != nil || power.lowPowerMode { ReadoutDivider(color: palette.line) }
                        Label(thermal.title, systemImage: "thermometer")
                            .foregroundStyle(thermal.color)
                            .help("macOS 报告的系统热状态")
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .toolbarReadout(palette)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func batteryBadge(_ battery: Battery) -> some View {
        let label: String
        let symbol: String
        switch battery.supply {
        case .charging:
            label = "充电中"
            symbol = "battery.100percent.bolt"
        case .externalPower:
            label = "已接电源"
            symbol = "powerplug"
        case .battery, .unknown:
            label = "电池"
            symbol = switch battery.percent {
            case .some(0...20): "battery.25percent"
            case .some(81...100): "battery.100percent"
            case .none: "battery.0percent"
            default: "battery.50percent"
            }
        }
        let percent = battery.percent.map { "\($0)%" } ?? "—"
        let isLow = battery.supply == .battery && (battery.percent ?? 100) <= 20
        return Label {
            HStack(spacing: 4) {
                Text(label).foregroundStyle(isLow ? palette.warning : palette.secondary)
                Text(percent).foregroundStyle(palette.ink).monospacedDigit()
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(isLow ? palette.warning : palette.secondary)
        }
    }

    private func thermalWarning(for state: ProcessInfo.ThermalState) -> (title: String, color: Color)? {
        switch state {
        case .nominal: nil
        case .fair: ("热状态偏高", palette.warning)
        case .serious: ("热状态过高", palette.redline)
        case .critical: ("热状态严重", palette.redline)
        @unknown default: nil
        }
    }
}

private struct ReadoutDivider: View {
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: 1, height: 10)
            .accessibilityHidden(true)
    }
}

private extension View {
    func toolbarReadout(_ palette: Palette) -> some View {
        padding(.horizontal, 8)
            .frame(height: 22)
            .overlay { Capsule().strokeBorder(palette.line.opacity(0.8)) }
            .fixedSize()
    }
}
