import SwiftUI

struct ProcessRanking: View {
    let palette: Palette
    let refreshSeconds: Int
    var metric: ProcessRankingMetric = .memory
    @State private var entries: [ProcessGroup]?
    @State private var loaded = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("应用与后台进程")
                Spacer()
                Text(metric == .cpu ? "CPU 占用" : "内存占用")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.secondary)

            if let entries, !entries.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if metric == .cpu && entry.isApplication {
                                Button {
                                    if !expanded.insert(entry.id).inserted { expanded.remove(entry.id) }
                                } label: {
                                    row(entry, rank: index + 1, expandable: true)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(expanded.contains(entry.id) ? "收起进程" : "展开单个进程")
                                if expanded.contains(entry.id) {
                                    ForEach(entry.processes.sorted { $0.value > $1.value }) { process in
                                        processRow(process)
                                    }
                                }
                            } else {
                                row(entry, rank: index + 1, expandable: false)
                            }
                            Divider()
                        }
                    }
                    .padding(.trailing, 7)
                }
                .frame(height: 238)
            } else {
                Text(loaded ? "暂无可读取的进程数据" : "正在采样进程…")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
            }

            Text(metric == .cpu ? "100% 相当于满载一个逻辑核心。"
                 : "按应用合计可读取的辅助进程。磁盘交换空间由 macOS 按整机报告。")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task(id: refreshSeconds, priority: .utility) {
            var schedule = SamplingSchedule(seconds: refreshSeconds)
            let sampler = ProcessRankingSampler()
            while true {
                do { try await schedule.waitUntilNextSample() } catch { return }
                let result = await sampler.refresh(metric)
                guard !Task.isCancelled else { return }
                switch result {
                case .warmingUp:
                    break
                case .unavailable:
                    entries = nil
                    loaded = true
                case .ready(let ranked):
                    entries = ranked
                    loaded = true
                }
                schedule.advance()
            }
        }
    }

    private func row(_ entry: ProcessGroup, rank: Int, expandable: Bool) -> some View {
        HStack(spacing: 8) {
            Text("\(rank)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.secondary)
                .frame(width: 23, alignment: .trailing)
                .accessibilityHidden(true)
            Image(systemName: entry.isApplication ? "macwindow" : "terminal")
                .foregroundStyle(metric == .cpu ? palette.cpu : palette.memory)
                .frame(width: 17)
                .accessibilityHidden(true)
            Text(entry.name)
                .lineLimit(1)
                .help(entry.name)
            if entry.processCount > 1 {
                Text("\(entry.processCount) 个进程")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.secondary)
                    .fixedSize()
            }
            Spacer(minLength: 4)
            Text(size(entry.value))
                .fontDesign(.monospaced)
                .fixedSize()
            if expandable {
                Image(systemName: expanded.contains(entry.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .frame(height: 33)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func processRow(_ process: ProcessShare) -> some View {
        HStack(spacing: 6) {
            Text(process.name).lineLimit(1)
            Text("PID \(process.id)").fixedSize()
            Spacer(minLength: 4)
            Text(size(process.value)).fontDesign(.monospaced).fixedSize()
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(palette.secondary)
        .padding(.leading, 48)
        .frame(height: 22)
        .accessibilityElement(children: .combine)
    }

    private func size(_ value: Double) -> String {
        if metric == .cpu {
            return (value * 100).formatted(.number.precision(.fractionLength(1))) + "%"
        }
        return ReadingFormat.processMemory(UInt64(value), mibPrecision: 1, gibPrecision: 2)
    }
}
