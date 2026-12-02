import SwiftUI

struct SystemOverview: View {
    let palette: Palette
    @State private var model: MacModel?

    var body: some View {
        HStack(spacing: 12) {
            fact("机型", model?.name ?? "—")
                .help(model?.identifier ?? "机型")
            divider
            fact("芯片", CPUHardware.current.model ?? "—")
            divider
            fact("内存", ReadingFormat.memory(ProcessInfo.processInfo.physicalMemory))
            divider
            fact("启动磁盘", Self.startupVolume?.volumeName ?? "—", detail: Self.startupCapacity)
            divider
            fact("macOS", Self.osVersion, badge: true)
        }
        .padding(.horizontal, 13)
        .frame(height: 46)
        .background(palette.panel.opacity(palette.dark ? 0.52 : 0.64), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(palette.line.opacity(0.8))
        }
        .task {
            model = await Task.detached(priority: .utility) { MacModel.current }.value
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: 1, height: 24)
            .accessibilityHidden(true)
    }

    private func fact(_ label: String, _ value: String, badge: Bool = false, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: badge ? 1 : 2) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .fixedSize()
                if let detail {
                    Text(detail)
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityLabel("总容量 \(detail)")
                }
            }
            .foregroundStyle(palette.secondary)
            Text(value)
                .font(.system(size: badge ? 11 : 12, weight: .semibold))
                .foregroundStyle(badge ? palette.gpu : palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, badge ? 6 : 0)
                .padding(.vertical, badge ? 2 : 0)
                .background(badge ? palette.gpu.opacity(0.12) : .clear, in: Capsule())
                .help(value)
        }
        .frame(minWidth: detail == nil ? nil : 110, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static let startupVolume =
        try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey])

    private static let startupCapacity = startupVolume?.volumeTotalCapacity.map {
        ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
    }

    private static let osVersion: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var number = "\(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion != 0 {
            number += ".\(version.patchVersion)"
        }
        switch version.majorVersion {
        case 26: return "Tahoe \(number)"
        case 15: return "Sequoia \(number)"
        case 14: return "Sonoma \(number)"
        default: return number
        }
    }()
}

private struct MacModel: Sendable {
    let name: String
    let identifier: String?

    static let current: Self? = {
        guard let hardware = SystemProfile.records(in: .hardware, detail: .basic).first,
              let name = hardware["machine_name"] as? String else { return nil }
        return Self(name: name, identifier: hardware["machine_model"] as? String)
    }()
}
