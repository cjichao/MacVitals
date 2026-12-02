import SwiftUI

struct TrendPanel: View {
    let samples: [TelemetrySample]
    let processHistory: [HistoricalProcessRanking]
    let palette: Palette
    let plotHeight: CGFloat
    @AppStorage(AppPreferenceKey.trendRange) private var range: TrendRange = .minute
    @State private var hover: TrendHover?
    @State private var review: TrendReview?
    @State private var showsHistory = false
    @FocusState private var chartsFocused: Bool

    private var labelScale: CGFloat { min(1.3, 1 + (plotHeight - 69) / 550) }

    private func sampleIndex(at position: Double, in visible: ArraySlice<TelemetrySample>) -> Int? {
        guard let end = visible.last?.time else { return nil }
        let target = end - (1 - position) * range.duration
        let nearestIndex = visible.indices.min { first, second in
            abs(visible[first].time - target) < abs(visible[second].time - target)
        }
        guard let nearest = nearestIndex,
              abs(visible[nearest].time - target) <= visible[nearest].refreshInterval.maximumGap / 2 else { return nil }
        return nearest
    }

    var body: some View {
        let visible = review?.samples ?? samples.drop(while: { (samples.last?.time ?? 0) - $0.time > range.duration })
        let selected = review?.selected ?? hover.flatMap { sampleIndex(at: $0.position, in: visible) }.map { visible[$0] }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
                Text("最近 \(range.minutes) 分钟")
                    .font(.system(size: 14 * labelScale, weight: .semibold))
                if let review {
                    reviewReadout(review.selected)
                    if let app = review.ranking?.cpu?.first {
                        Text("CPU 最高 · \(app.name)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                            .help("\(app.name) · CPU \(ReadingFormat.percent(app.value))")
                    }
                } else if let coverageLabel {
                    Text(coverageLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
                Spacer()
                if review != nil { historyButton }
                reviewButton(in: visible)
                Picker("趋势时间范围", selection: $range) {
                    ForEach(TrendRange.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: range) { returnToLive() }
            }

            HStack(spacing: 16) {
                ForEach(Metric.allCases, id: \.self) { metric in
                    if metric != .cpu {
                        Rectangle()
                            .fill(palette.line)
                            .frame(width: 1)
                            .accessibilityHidden(true)
                    }
                    TrendChart(metric: metric, range: range, samples: visible, selected: selected,
                               isReviewing: review != nil, showsTooltip: review == nil && hover?.metric == metric,
                               palette: palette, plotHeight: plotHeight, labelScale: labelScale) { position in
                        guard review == nil else { return }
                        if let position {
                            hover = TrendHover(metric: metric, position: position)
                        } else if hover?.metric == metric {
                            hover = nil
                        }
                    } onSelect: { position in
                        guard let index = sampleIndex(at: position, in: visible) else { return }
                        lock(in: visible, at: index)
                    }
                }
            }
            .frame(height: plotHeight + 8 + 28 * labelScale)
            .focusable()
            .focusEffectDisabled()
            .focused($chartsFocused)
            .onKeyPress(.leftArrow) { step(by: -1, in: visible) }
            .onKeyPress(.rightArrow) { step(by: 1, in: visible) }
            .onKeyPress(.escape) {
                guard review != nil else { return .ignored }
                returnToLive()
                return .handled
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 13)
        .instrumentPanel(palette)
    }

    private var historyButton: some View {
        Button {
            showsHistory.toggle()
        } label: {
            Label("历史排行", systemImage: "chart.bar.xaxis")
                .font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .help("查看所选时刻的 CPU 和内存增长排行")
        .popover(isPresented: $showsHistory, arrowEdge: .top) {
            if let review {
                HistoricalProcessRankingView(selectedAt: review.selected.recordedAt, ranking: review.ranking,
                                             canStepBack: review.index > review.samples.startIndex,
                                             canStepForward: review.index + 1 < review.samples.endIndex,
                                             palette: palette) { offset in
                    _ = step(by: offset, in: review.samples)
                }
            }
        }
        .onChange(of: showsHistory) { _, isShowing in
            if !isShowing, review != nil { chartsFocused = true }
        }
    }

    private var coverageLabel: String? {
        guard let first = samples.first, let last = samples.last else { return "正在积累数据" }
        let seconds = Int((last.time - first.time).rounded())
        guard seconds < Int(range.duration) else { return nil }
        if seconds == 0 { return "正在积累数据" }
        let span = seconds < 60 ? "\(seconds) 秒" : "\(seconds / 60) 分 \(seconds % 60) 秒"
        return "已有 \(span)数据"
    }

    private func reviewReadout(_ sample: TelemetrySample) -> some View {
        let time = sample.recordedAt.formatted(.dateTime.hour().minute().second())
        let readings = Metric.allCases.map { metric in
            "\(metric.abbreviation) \(ReadingFormat.percent(metric.value(in: sample)))"
        }
        return HStack(spacing: 8) {
            Text(time)
                .foregroundStyle(palette.secondary)
            ForEach(Metric.allCases.indices, id: \.self) { index in
                Text(readings[index])
                    .foregroundStyle(Metric.allCases[index].accent(in: palette))
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("锁定采样 \(time)，\(readings.joined(separator: "，"))")
    }

    private func reviewButton(in visible: ArraySlice<TelemetrySample>) -> some View {
        Button {
            if review != nil {
                returnToLive()
            } else if let last = visible.indices.last {
                lock(in: visible, at: last)
            }
        } label: {
            Label(review == nil ? "锁定回看" : "返回实时", systemImage: review == nil ? "lock" : "play.fill")
                .font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .disabled(visible.isEmpty)
        .help(review == nil ? "点击图中任一点也可锁定" : "左右方向键逐点回看，Esc 返回实时")
    }

    private func lock(in visible: ArraySlice<TelemetrySample>, at index: Int) {
        if var current = review {
            current.index = index
            review = current
        } else {
            review = TrendReview(samples: visible, processHistory: processHistory, index: index)
        }
        hover = nil
        if !showsHistory { chartsFocused = true }
    }

    private func returnToLive() {
        review = nil
        hover = nil
        showsHistory = false
    }

    private func step(by offset: Int, in visible: ArraySlice<TelemetrySample>) -> KeyPress.Result {
        guard let last = visible.indices.last else { return .ignored }
        let index = (review?.index ?? last) + offset
        lock(in: visible, at: max(visible.startIndex, min(index, last)))
        return .handled
    }
}

private struct TrendReview {
    let samples: ArraySlice<TelemetrySample>
    let processHistory: [HistoricalProcessRanking]
    var index: Int

    var selected: TelemetrySample { samples[index] }
    var ranking: HistoricalProcessRanking? { HistoricalProcessRanking.at(selected.time, in: processHistory) }
}

private struct TrendHover {
    let metric: Metric
    let position: Double
}

enum TrendRange: Int, CaseIterable {
    case minute = 1, five = 5, fifteen = 15

    var minutes: Int { rawValue }
    var duration: TimeInterval { Double(minutes * 60) }
    var label: String { "\(minutes) 分钟" }

    var ticks: [Int] {
        switch self {
        case .minute: [60, 50, 30, 10, 0]
        case .five: [300, 240, 180, 120, 60, 0]
        case .fifteen: [900, 720, 540, 360, 180, 0]
        }
    }
}

private enum TrendScale {
    static let inset: CGFloat = 3

    static func x(_ position: Double, width: CGFloat) -> CGFloat {
        inset + max(1, width - inset * 2) * position
    }

    static func position(_ x: CGFloat, width: CGFloat) -> Double {
        min(1, max(0, (x - inset) / max(1, width - inset * 2)))
    }

    static func position(time: TimeInterval, end: TimeInterval, duration: TimeInterval) -> Double {
        max(0, 1 - (end - time) / duration)
    }

    static func ageLabel(_ seconds: Int) -> String {
        if seconds == 0 { return "现在" }
        if seconds > 60 {
            let remainder = seconds % 60
            return remainder == 0 ? "\(seconds / 60)m 前" : "\(seconds / 60)m \(remainder)s 前"
        }
        return "\(seconds)s 前"
    }
}

private struct TrendChart: View {
    let metric: Metric
    let range: TrendRange
    let samples: ArraySlice<TelemetrySample>
    let selected: TelemetrySample?
    let isReviewing: Bool
    let showsTooltip: Bool
    let palette: Palette
    let plotHeight: CGFloat
    let labelScale: CGFloat
    let onHover: (Double?) -> Void
    let onSelect: (Double) -> Void

    private var accent: Color { metric.accent(in: palette) }
    private var axisWidth: CGFloat { 28 * labelScale }
    private var stats: (average: Double, peak: Double)? {
        let values = samples.compactMap { metric.value(in: $0) }
        guard let peak = values.max() else { return nil }
        return (values.reduce(0, +) / Double(values.count), peak)
    }
    private var fillOpacity: Double {
        switch metric {
        case .cpu: 0.30
        case .gpu: 0.22
        case .memory: 0.14
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 5, height: 5)
                Text(metric.abbreviation)
                    .font(.system(size: 10 * labelScale, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                Spacer()
                if let stats {
                    Text("平均 \(ReadingFormat.percent(stats.average)) · 峰值 \(ReadingFormat.percent(stats.peak))")
                        .foregroundStyle(palette.secondary)
                }
            }
            .foregroundStyle(accent)
            .accessibilityHidden(true)

            HStack(spacing: 7) {
                VStack(alignment: .trailing) {
                    Text("100%")
                    Spacer(minLength: 0)
                    Text("0%")
                }
                .frame(width: axisWidth, alignment: .trailing)

                interactiveChart
            }
            .frame(height: plotHeight)

            timeAxis.padding(.leading, axisWidth + 7)
        }
        .font(.system(size: 9 * labelScale, weight: .medium, design: .monospaced))
        .foregroundStyle(palette.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title)最近 \(range.label)的趋势")
        .accessibilityValue(selectionSummary ?? accessibilitySummary)
        .accessibilityHint("按左右方向键查看采样点，按 Esc 返回实时。")
    }

    private var timeAxis: some View {
        GeometryReader { geometry in
            ForEach(range.ticks, id: \.self) { age in
                let width = geometry.size.width
                let x = TrendScale.x(1 - Double(age) / range.duration, width: width)
                Text(isReviewing && age == 0 ? "锁定时" : TrendScale.ageLabel(age))
                    .fixedSize()
                    .position(x: age == 0 ? width - (isReviewing ? 14 : 11) * labelScale : x, y: 6 * labelScale)
            }
        }
        .frame(height: 12 * labelScale)
    }

    private var interactiveChart: some View {
        GeometryReader { geometry in
            chart
                .overlay {
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                onHover(TrendScale.position(location.x, width: geometry.size.width))
                            case .ended:
                                onHover(nil)
                            }
                        }
                        .onTapGesture(coordinateSpace: .local) { location in
                            onSelect(TrendScale.position(location.x, width: geometry.size.width))
                        }
                    }
                .overlay(alignment: .topLeading) {
                    if showsTooltip, let selected, let end = samples.last?.time {
                        let width = geometry.size.width
                        let x = TrendScale.x(TrendScale.position(time: selected.time, end: end,
                                                                 duration: range.duration), width: width)
                        let halfTooltip = TrendTooltip.width / 2
                        let offset = x < width / 2 ? halfTooltip + 8 : -halfTooltip - 8
                        TrendTooltip(sample: selected, label: ageLabel(for: selected, end: end), palette: palette)
                            .position(x: min(width - halfTooltip, max(halfTooltip, x + offset)),
                                      y: min(34, plotHeight / 5))
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    private func ageLabel(for sample: TelemetrySample, end: TimeInterval) -> String {
        TrendScale.ageLabel(Int((end - sample.time).rounded()))
    }

    private var selectionSummary: String? {
        guard let selected else { return nil }
        if isReviewing {
            return "锁定采样 \(ReadingFormat.percent(metric.value(in: selected)))"
        }
        guard showsTooltip, let end = samples.last?.time else { return nil }
        let values = Metric.allCases.map { "\($0.abbreviation) \(ReadingFormat.percent($0.value(in: selected)))" }
        return ([ageLabel(for: selected, end: end)] + values + [memoryTrendCaption(selected)]).joined(separator: "，")
    }

    private var accessibilitySummary: String {
        guard let stats else { return "暂无数据" }
        return "平均 \(ReadingFormat.percent(stats.average))，峰值 \(ReadingFormat.percent(stats.peak))"
    }

    private var chart: some View {
        Canvas { context, size in
            let top: CGFloat = 4
            let bottom = size.height - top
            let left = TrendScale.x(0, width: size.width)
            let right = TrendScale.x(1, width: size.width)

            let grid = Path { path in
                for age in range.ticks {
                    let x = TrendScale.x(1 - Double(age) / range.duration, width: size.width)
                    path.move(to: CGPoint(x: x, y: top))
                    path.addLine(to: CGPoint(x: x, y: bottom))
                }
                for position in 0...2 {
                    let y = top + (bottom - top) * Double(position) / 2
                    path.move(to: CGPoint(x: left, y: y))
                    path.addLine(to: CGPoint(x: right, y: y))
                }
            }
            context.stroke(grid, with: .color(palette.line), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

            guard let end = samples.last?.time else { return }
            var segments: [[CGPoint]] = []
            var segment: [CGPoint] = []
            var previous: TelemetrySample?

            for sample in samples {
                let elapsed = previous.map { sample.time - $0.time } ?? 0
                let maximumGap = max(previous?.refreshInterval.maximumGap ?? 0, sample.refreshInterval.maximumGap)
                previous = sample
                let value = metric.value(in: sample)
                if elapsed > maximumGap || value == nil {
                    if !segment.isEmpty { segments.append(segment) }
                    segment = []
                }
                guard let value else { continue }
                let position = TrendScale.position(time: sample.time, end: end, duration: range.duration)
                segment.append(CGPoint(
                    x: TrendScale.x(position, width: size.width),
                    y: bottom - (bottom - top) * value
                ))
            }
            if !segment.isEmpty { segments.append(segment) }

            for points in segments {
                guard let first = points.first, let last = points.last else { continue }
                if points.count > 1 {
                    var line = Path()
                    line.move(to: first)
                    line.addLines(Array(points.dropFirst()))
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: bottom))
                    area.addLine(to: CGPoint(x: first.x, y: bottom))
                    area.closeSubpath()
                    context.fill(area, with: .linearGradient(
                        Gradient(colors: [accent.opacity(fillOpacity), accent.opacity(fillOpacity * 0.05)]),
                        startPoint: CGPoint(x: 0, y: top),
                        endPoint: CGPoint(x: 0, y: bottom)
                    ))
                    context.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                }
                if points.count == 1 || last.x >= right {
                    context.fill(
                        Path(ellipseIn: CGRect(x: last.x - 2.25, y: last.y - 2.25, width: 4.5, height: 4.5)),
                        with: .color(accent)
                    )
                }
            }

            if let selected {
                let x = TrendScale.x(TrendScale.position(time: selected.time, end: end,
                                                         duration: range.duration), width: size.width)
                let guide = Path { path in
                    path.move(to: CGPoint(x: x, y: top))
                    path.addLine(to: CGPoint(x: x, y: bottom))
                }
                context.stroke(guide, with: .color(palette.secondary),
                               style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                if let value = metric.value(in: selected) {
                    let y = bottom - (bottom - top) * value
                    let dot = Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                    context.fill(dot, with: .color(accent))
                    context.stroke(dot, with: .color(palette.panel), lineWidth: 1.2)
                }
            }
        }
    }
}

private struct TrendTooltip: View {
    static let width: CGFloat = 204
    let sample: TelemetrySample
    let label: String
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.secondary)
            HStack(spacing: 10) {
                ForEach(Metric.allCases, id: \.self) { metric in
                    Text("\(metric.abbreviation) \(ReadingFormat.percent(metric.value(in: sample)))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(metric.accent(in: palette))
                        .fixedSize()
                }
            }
            Text(memoryTrendCaption(sample))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.secondary)
        }
        .padding(.vertical, 8)
        .frame(width: Self.width)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.line) }
        .shadow(color: .black.opacity(0.16), radius: 6, x: 0, y: 3)
        .accessibilityHidden(true)
    }
}

private func memoryTrendCaption(_ sample: TelemetrySample) -> String {
    "内存压力 \(sample.memory?.pressure?.title ?? "—") · Swap \(ReadingFormat.memory(sample.memory?.swap?.used))"
}
