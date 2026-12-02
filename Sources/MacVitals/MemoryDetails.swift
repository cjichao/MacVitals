import SwiftUI

struct MemoryDetails: View {
    @Environment(SystemMonitor.self) private var monitor
    @Environment(\.colorScheme) private var colorScheme
    @State private var hardware: MemoryHardware?
    @State private var showsRanking: Bool

    init(showRankingInitially: Bool = false) {
        _showsRanking = State(initialValue: showRankingInitially)
    }

    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("内存详情")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                LiveMemoryPressureStatus(palette: palette)
            }

            Picker("内存详情视图", selection: $showsRanking) {
                Text("概览").tag(false)
                Text("占用排行").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if showsRanking {
                ProcessRanking(palette: palette, refreshSeconds: monitor.refreshInterval.rankingSeconds)
            } else {
                overview(monitor.latest?.memory)
            }
        }
        .padding(16)
        .frame(width: 390)
        .background(palette.panel)
        .foregroundStyle(palette.ink)
    }

    private func overview(_ memory: MemoryReading?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MemoryPressureHistory(samples: monitor.samples, palette: palette)

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 7) {
                    reading("物理内存", memory?.total ?? ProcessInfo.processInfo.physicalMemory)
                    reading("已使用内存", memory?.used)
                    reading("已缓存文件", memory?.cached)
                    reading("已用交换", memory?.swap?.used)
                    reading("已分配交换", memory?.swap?.allocated)
                }
                Divider().frame(height: 96)
                VStack(spacing: 7) {
                    reading("App 内存", memory?.app)
                    reading("联动内存", memory?.wired)
                    reading("已压缩", memory?.compressed)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text(hardware?.unified == true ? "统一内存规格" : "内存规格")
                    .font(.system(size: 12, weight: .semibold))
                if let hardware {
                    detailRow("类型", hardware.type ?? "系统未报告")
                    if let manufacturer = hardware.manufacturer {
                        detailRow("厂商", manufacturer)
                    }
                    detailRow("标称速率", hardware.rate ?? "系统未报告")
                    if let bandwidth = hardware.peakBandwidth {
                        detailRow("峰值带宽", bandwidth + "（官方规格）")
                    }
                } else {
                    Text("正在读取硬件规格…")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                }
            }
            .task {
                guard hardware == nil else { return }
                let reading = await Task.detached(priority: .utility) { MemoryHardware.current }.value
                if !Task.isCancelled { hardware = reading }
            }
        }
    }

    private func reading(_ label: String, _ bytes: UInt64?) -> some View {
        detailRow(label, ReadingFormat.memory(bytes, precision: 2))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        ReadingRow(label: label, value: value, palette: palette, spacing: 6)
            .font(.system(size: 12, weight: .medium))
            .accessibilityElement(children: .combine)
    }
}

private struct LiveMemoryPressureStatus: View {
    let palette: Palette
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        MemoryPressureStatus(level: monitor.latest?.memory?.pressure, palette: palette)
    }
}

struct MemoryPressureStatus: View {
    let level: MemoryPressure?
    let palette: Palette

    var body: some View {
        let color = level?.color(in: palette) ?? palette.secondary
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(level?.title ?? "暂无数据")
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(color)
    }
}

private struct MemoryPressureHistory: View {
    let samples: [TelemetrySample]
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("内存压力 · 最近 60 秒")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.secondary)

            GeometryReader { geometry in
                let paths = pressurePaths(in: geometry.size)
                ZStack {
                    ForEach([MemoryPressure.normal, .warning, .critical], id: \.self) { level in
                        if let path = paths[level] {
                            path.fill(level.color(in: palette).opacity(0.8))
                        }
                    }
                }
            }
            .frame(height: 28)
            .background(palette.face)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .accessibilityHidden(true)
        }
    }

    private func pressurePaths(in size: CGSize) -> [MemoryPressure: Path] {
        guard size.width > 0, let end = samples.last?.time else { return [:] }
        let start = samples.lastIndex(where: { end - $0.time > 60 }).map { $0 + 1 } ?? samples.startIndex
        var paths: [MemoryPressure: Path] = [:]
        var pending: (level: MemoryPressure, rect: CGRect)?
        for index in start..<samples.endIndex {
            let sample = samples[index]
            guard let level = sample.memory?.pressure else { continue }
            let next = index + 1 < samples.endIndex ? samples[index + 1] : nil
            let elapsedToNext = max(0, (next?.time ?? end) - sample.time)
            let maximumGap = max(sample.refreshInterval.maximumGap, next?.refreshInterval.maximumGap ?? 0)
            let span = elapsedToNext <= maximumGap ? elapsedToNext : Double(sample.refreshInterval.rawValue)
            let x = size.width * (1 - (end - sample.time) / 60)
            let width = max(1, size.width * span / 60)
            let height = size.height * level.chartHeight
            let rect = CGRect(x: min(x, max(0, size.width - 1)), y: size.height - height,
                              width: width, height: height)
            if let previous = pending, previous.level == level, rect.minX <= previous.rect.maxX + 0.001 {
                pending = (level, previous.rect.union(rect))
            } else {
                if let previous = pending { paths[previous.level, default: Path()].addRect(previous.rect) }
                pending = (level, rect)
            }
        }
        if let pending { paths[pending.level, default: Path()].addRect(pending.rect) }
        return paths
    }
}

extension MemoryPressure {
    var title: String {
        switch self {
        case .normal: "正常"
        case .warning: "偏高"
        case .critical: "严重"
        }
    }

    var chartHeight: Double {
        switch self {
        case .normal: 0.30
        case .warning: 0.64
        case .critical: 1
        }
    }

    func color(in palette: Palette) -> Color {
        switch self {
        case .normal: palette.live
        case .warning: palette.warning
        case .critical: palette.redline
        }
    }
}

