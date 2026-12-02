import SwiftUI

struct CoreDetails: View {
    @Environment(SystemMonitor.self) private var monitor
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsRanking: Bool

    init(showRankingInitially: Bool = false) {
        _showsRanking = State(initialValue: showRankingInitially)
    }

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CPU 详情")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(showsRanking ? "每 \(monitor.refreshInterval.rankingSeconds) 秒更新" : monitor.refreshInterval.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }
            Picker("CPU 详情视图", selection: $showsRanking) {
                Text("核心详情").tag(false)
                Text("占用排行").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if showsRanking {
                ProcessRanking(palette: palette, refreshSeconds: monitor.refreshInterval.rankingSeconds, metric: .cpu)
            } else {
                coreReadings
            }
        }
        .padding(16)
        .frame(width: 350)
        .background(palette.panel)
        .foregroundStyle(palette.ink)
    }

    private var coreReadings: some View {
        let readings = monitor.latest?.cores ?? []
        let coreCount = readings.isEmpty ? monitor.coreCount : readings.count
        return ScrollView {
            LazyVStack(spacing: 9) {
                ForEach(0..<coreCount, id: \.self) { index in
                    UtilizationRow(label: "CPU \(index + 1)",
                                   fraction: readings.indices.contains(index) ? readings[index] : nil,
                                   accent: palette.cpu, palette: palette).equatable()
                }
            }
            .padding(.trailing, 6)
        }
        .frame(height: CGFloat(max(17, min(coreCount, 11) * 26 - 9)))
    }
}

struct GPUDetails: View {
    @Environment(SystemMonitor.self) private var monitor
    @Environment(\.colorScheme) private var colorScheme
    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        let gpu = monitor.latest?.gpu
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("GPU 引擎详情")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(monitor.refreshInterval.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }

            Divider()

            UtilizationRow(label: "整卡", fraction: gpu?.fraction, accent: palette.gpu, palette: palette).equatable()
            UtilizationRow(label: "渲染引擎", fraction: gpu?.rendererFraction, accent: palette.gpu, palette: palette).equatable()
            UtilizationRow(label: "分块引擎", fraction: gpu?.tilerFraction, accent: palette.gpu, palette: palette).equatable()
            Divider()

            Text("macOS 未提供逐个 GPU 核心的使用率。")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondary)
        }
        .padding(16)
        .frame(width: 328)
        .background(palette.panel)
        .foregroundStyle(palette.ink)
    }
}

private struct UtilizationRow: View, Equatable {
    let label: String
    let percent: Int?
    let accent: Color
    let palette: Palette

    init(label: String, fraction: Double?, accent: Color, palette: Palette) {
        self.label = label
        percent = ReadingFormat.wholePercent(fraction)
        self.accent = accent
        self.palette = palette
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.label == rhs.label && lhs.percent == rhs.percent
            && lhs.accent == rhs.accent && lhs.palette.dark == rhs.palette.dark
    }

    var body: some View {
        let usage = percent.map { "\($0)%" }
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(palette.secondary)
                .frame(minWidth: 52, alignment: .leading)
            UtilizationFill(fraction: CGFloat(percent ?? 0) / 100)
                .fill(accent)
                .background(palette.line, in: Capsule())
                .frame(height: 6)
            Text(usage ?? "—")
                .frame(width: 36, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium, design: .monospaced))
        .frame(height: 17)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(usage ?? "暂无数据")
    }
}

private struct UtilizationFill: Shape {
    let fraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let width = rect.width * fraction
        let radius = min(width, rect.height) / 2
        return Path(roundedRect: CGRect(origin: rect.origin, size: CGSize(width: width, height: rect.height)),
                    cornerRadius: radius)
    }
}
