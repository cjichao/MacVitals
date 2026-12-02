import AppKit
import SwiftUI

enum MenuBarReading: String, CaseIterable {
    case summary, cpu, gpu, memory, network

    var title: String {
        switch self {
        case .summary: "CPU 与内存压力"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "内存"
        case .network: "网速"
        }
    }

    func caption(for sample: TelemetrySample?) -> String {
        switch self {
        case .summary: "CPU \(ReadingFormat.percent(sample?.cpu)) · \(sample?.memory?.pressure?.title ?? "—")"
        case .cpu: "CPU \(ReadingFormat.percent(sample?.cpu))"
        case .gpu: "GPU \(ReadingFormat.percent(sample?.gpu?.fraction))"
        case .memory: "RAM \(ReadingFormat.percent(sample?.memory?.fraction))"
        case .network: title
        }
    }
}

struct MenuBarMonitorLabel: View {
    let monitor: SystemMonitor
    let reading: MenuBarReading

    var body: some View {
        if reading == .network {
            let speed = monitor.networkSpeed
            MenuBarNetworkLabel(download: NetworkSpeed.formatted(speed?.download),
                                upload: NetworkSpeed.formatted(speed?.upload))
                .equatable()
        } else {
            let summary = reading.caption(for: monitor.latest)
            Label(summary, systemImage: "speedometer")
                .labelStyle(.titleAndIcon)
                .accessibilityLabel("MacVitals，\(summary)")
        }
    }
}

private struct MenuBarNetworkLabel: View, Equatable {
    private static let networkIcon = NSImage(systemSymbolName: "network", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))

    let download: String
    let upload: String

    var body: some View {
        Image(nsImage: image)
            .accessibilityLabel("MacVitals，下载 \(download)，上传 \(upload)")
    }

    private var image: NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium),
            .foregroundColor: NSColor.black
        ]
        let downloadLine = NSAttributedString(
            string: "↓ \(download.replacingOccurrences(of: " ", with: ""))", attributes: attributes
        )
        let uploadLine = NSAttributedString(
            string: "↑ \(upload.replacingOccurrences(of: " ", with: ""))", attributes: attributes
        )
        let icon = Self.networkIcon
        let textOffset = icon.map { ceil($0.size.width) + 3 } ?? 0
        let textWidth = max(50, ceil(max(downloadLine.size().width, uploadLine.size().width)) + 2)
        let height: CGFloat = 20
        let image = NSImage(size: NSSize(width: textOffset + textWidth, height: height), flipped: true) { _ in
            if let icon {
                let frame = NSRect(x: 0, y: (height - icon.size.height) / 2,
                                   width: icon.size.width, height: icon.size.height)
                icon.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1,
                          respectFlipped: true, hints: nil)
            }
            downloadLine.draw(at: NSPoint(x: textOffset + 1, y: 0))
            uploadLine.draw(at: NSPoint(x: textOffset + 1, y: 9))
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct MonitorMenu: View {
    let monitor: SystemMonitor
    let alerts: LoadAlerts
    @Binding var reading: MenuBarReading
    var inMenuBar = true
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(inMenuBar ? "MacVitals" : "监控简报", systemImage: "speedometer").font(.headline)
                Spacer()
                if inMenuBar {
                    Button("打开仪表盘") {
                        NSApp.activate()
                        openWindow(id: "dashboard")
                    }
                }
            }
            Divider()

            let sample = monitor.latest
            HStack(spacing: 12) {
                ForEach(Metric.allCases, id: \.self) { metric in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.abbreviation).font(.caption).foregroundStyle(.secondary)
                        Text(ReadingFormat.percent(metric.value(in: sample)))
                            .font(.system(.title3, design: .monospaced, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("内存压力 \(sample?.memory?.pressure?.title ?? "—") · 已用 Swap \(ReadingFormat.memory(sample?.memory?.swap?.used))")
                .font(.caption)
                .foregroundStyle(.secondary)
            let network = monitor.networkSpeed
            Text("下载 \(NetworkSpeed.formatted(network?.download)) · 上传 \(NetworkSpeed.formatted(network?.upload))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()

            Picker("菜单栏显示", selection: $reading) {
                ForEach(MenuBarReading.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }

            LoadAlertSetting(alerts: alerts)

            if inMenuBar {
                Divider()
                SettingsLink { Label("设置…", systemImage: "gearshape") }
                    .simultaneousGesture(TapGesture().onEnded { NSApp.activate() })
                Button("退出 MacVitals") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 304)
    }
}
