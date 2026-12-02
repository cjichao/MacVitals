import SwiftUI

struct HistoricalProcessRankingView: View {
    let selectedAt: Date
    let ranking: HistoricalProcessRanking?
    let canStepBack: Bool
    let canStepForward: Bool
    let palette: Palette
    let step: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("历史排行")
                    .font(.system(size: 15, weight: .semibold))
                Text(selectedAt, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondary)
                Spacer()
                stepButton("上一个采样点", symbol: "chevron.left", enabled: canStepBack, offset: -1)
                stepButton("下一个采样点", symbol: "chevron.right", enabled: canStepForward, offset: 1)
            }

            if let ranking {
                Divider()
                section("CPU 占用", entries: ranking.cpu, color: palette.cpu,
                        pending: "此时尚未取得完整的 CPU 采样", empty: "此时没有可读取的 App CPU 占用") {
                    $0.formatted(.percent.precision(.fractionLength(1)))
                }
                Divider()
                section("过去 1 分钟内存增长", entries: ranking.memoryGrowth, color: palette.memory,
                        pending: "此时尚未积累完整的 1 分钟内存历史", empty: "这段时间没有检测到 App 内存净增长") {
                    "+" + ReadingFormat.processMemory($0, mibPrecision: 1, gibPrecision: 2)
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("进程采样 \(ranking.recordedAt.formatted(.dateTime.hour().minute().second()))")
                    Text("按 App 合计可读取的进程。CPU 100% 相当于一个逻辑核心满载。")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .foregroundStyle(palette.secondary)
            } else {
                Text("该时刻附近暂无进程采样")
                    .font(.callout)
                    .foregroundStyle(palette.secondary)
                    .padding(.vertical, 8)
            }
        }
        .padding(16)
        .frame(width: 360)
        .foregroundStyle(palette.ink)
        .background(palette.panel)
    }

    private func stepButton(_ title: String, symbol: String, enabled: Bool, offset: Int) -> some View {
        Button { step(offset) } label: {
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
        }
        .controlSize(.small)
        .disabled(!enabled)
        .help(title)
    }

    private func section<Value>(_ title: String, entries: [RankedApplication<Value>]?, color: Color,
                                pending: String, empty: String, format: @escaping (Value) -> String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .accessibilityAddTraits(.isHeader)
            if let entries, !entries.isEmpty {
                ForEach(entries) { entry in
                    HStack(spacing: 8) {
                        Text(entry.name)
                            .lineLimit(1)
                            .help(entry.name)
                        Spacer(minLength: 0)
                        Text(format(entry.value))
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text(entries == nil ? pending : empty)
                    .foregroundStyle(palette.secondary)
            }
        }
        .font(.system(size: 12, weight: .medium))
    }
}
