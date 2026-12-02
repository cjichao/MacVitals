import SwiftUI

struct InstrumentCard: View {
    static let sideInset: CGFloat = 17
    let metric: Metric
    let sample: TelemetrySample?
    let coreCount: Int
    let palette: Palette
    let dialScale: CGFloat

    @State private var showsDetails = false
    @State private var showsRanking = false
    private var accent: Color { metric.accent(in: palette) }
    private var fraction: Double? { metric.value(in: sample) }
    private var hardware: CPUHardware { .current }
    private var subtitle: String? {
        switch metric {
        case .cpu: hardware.model
        case .gpu: sample?.gpu?.name
        case .memory: "已用 \(memoryDetail)"
        }
    }
    private var displayedCoreCount: Int {
        guard let cores = sample?.cores, !cores.isEmpty else { return coreCount }
        return cores.count
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 9) {
                Image(systemName: metric.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(metric.title)
                        .font(.system(size: 15, weight: .semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if metric != .gpu {
                    rankingButton
                }
                Text(metric.abbreviation)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .frame(height: 34)

            Dial(
                metric: metric,
                fraction: fraction,
                pressure: sample?.memory?.pressure,
                palette: palette,
                scale: dialScale
            )

            Rectangle()
                .fill(palette.line)
                .frame(height: 1)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                switch metric {
                case .cpu:
                    HStack {
                        Text(hardware.topology(logicalCores: displayedCoreCount))
                            .foregroundStyle(palette.ink)
                        Spacer(minLength: 8)
                        detailsButton
                    }
                    factRow(hardware.frequency?.label ?? "CPU 频率",
                            value: hardware.frequency?.value ?? "暂无数据")
                case .gpu:
                    HStack {
                        Text(sample?.gpu?.coreCount.map { "\($0) 个 GPU 核心" } ?? "GPU 核心数未知")
                            .foregroundStyle(palette.ink)
                        Spacer(minLength: 8)
                        detailsButton
                    }
                    factRow(sample?.gpu?.usesUnifiedMemory == true ? "GPU 统一内存占用" : "GPU 系统内存占用",
                            value: ReadingFormat.memory(sample?.gpu?.memoryUsed, precision: 2))
                case .memory:
                    HStack(spacing: 8) {
                        Text("已用交换")
                            .foregroundStyle(palette.secondary)
                        Text(ReadingFormat.memory(sample?.memory?.swap?.used))
                            .fontDesign(.monospaced)
                        Spacer(minLength: 8)
                        detailsButton
                    }
                }
            }
            .font(.system(size: 12, weight: .medium))
            .frame(height: 49)
        }
        .padding(.horizontal, Self.sideInset)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .instrumentPanel(palette)
    }

    private var rankingButton: some View {
        Button {
            showsRanking = true
        } label: {
            Label("占用排行", systemImage: "chart.bar.xaxis")
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
        }
        .buttonStyle(DetailsButtonStyle(palette: palette))
        .accessibilityLabel("\(metric.title)占用排行")
        .popover(isPresented: $showsRanking, arrowEdge: .bottom) {
            if metric == .cpu {
                CoreDetails(showRankingInitially: true)
            } else {
                MemoryDetails(showRankingInitially: true)
            }
        }
    }

    private var detailsButton: some View {
        let title = switch metric {
        case .cpu: "核心详情"
        case .gpu: "引擎详情"
        case .memory: "内存详情"
        }
        return Button {
            showsDetails.toggle()
        } label: {
            Label(title, systemImage: "list.bullet")
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
        }
        .buttonStyle(DetailsButtonStyle(palette: palette))
        .accessibilityLabel(metric == .memory ? title : "\(metric.abbreviation) \(title)")
        .popover(isPresented: $showsDetails, arrowEdge: .top) {
            switch metric {
            case .cpu: CoreDetails()
            case .gpu: GPUDetails()
            case .memory: MemoryDetails()
            }
        }
    }

    private func factRow(_ label: String, value: String) -> some View {
        ReadingRow(label: label, value: value, palette: palette)
            .foregroundStyle(palette.ink)
    }

    private var memoryDetail: String {
        guard let memory = sample?.memory else { return "—" }
        return "\(ReadingFormat.memory(memory.used, showUnit: false)) / \(ReadingFormat.memory(memory.total))"
    }
}

private struct DetailsButtonStyle: ButtonStyle {
    let palette: Palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(palette.ink)
            .frame(minHeight: 25)
            .background(palette.line.opacity(configuration.isPressed ? 0.95 : 0.50),
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct Dial: View {
    let metric: Metric
    let fraction: Double?
    let pressure: MemoryPressure?
    let palette: Palette
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { metric.accent(in: palette) }
    private var liveColor: Color {
        if metric == .memory {
            switch pressure {
            case .warning: return palette.warning
            case .critical: return palette.redline
            default: return accent
            }
        }
        return (fraction ?? 0) > DialThresholds.danger ? palette.redline : accent
    }
    private var pressureCaption: String { "内存压力 · \(pressure?.title ?? "暂无数据")" }

    var body: some View {
        let center = DialGeometry.center
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accent.opacity(palette.dark ? 0.10 : 0.055), palette.face, palette.face],
                        center: .center, startRadius: 0, endRadius: 113 * scale
                    )
                )
                .overlay { Circle().strokeBorder(palette.line, lineWidth: scale) }
                .frame(width: 222 * scale, height: 222 * scale)
                .position(x: center.x * scale, y: center.y * scale)

            DialFace(metric: metric, palette: palette, scale: scale).equatable()
            LayerDial(fraction: fraction, accent: liveColor, dark: palette.dark, reduceMotion: reduceMotion)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 2 * scale) {
                Text(ReadingFormat.wholePercent(fraction).map(String.init) ?? "—")
                    .font(.system(size: 43 * scale, weight: .bold, design: .monospaced))
                    .tracking(-2.8 * scale)
                    .foregroundStyle(liveColor == accent ? palette.ink : liveColor)
                if fraction != nil {
                    Text("%")
                        .font(.system(size: 16 * scale, weight: .semibold, design: .monospaced))
                        .foregroundStyle(liveColor)
                }
            }
            .position(x: center.x * scale, y: 167 * scale)

            if metric == .memory {
                Text(pressureCaption)
                    .font(.system(size: 11 * scale, weight: .semibold))
                    .foregroundStyle(pressure?.color(in: palette) ?? palette.secondary)
                    .position(x: center.x * scale, y: 198 * scale)
            }
        }
        .frame(width: DialGeometry.size.width * scale, height: DialGeometry.size.height * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fraction == nil ? "使用率暂无数据" : "使用率 \(ReadingFormat.percent(fraction))")
        .accessibilityValue(metric == .memory ? pressureCaption : "")
    }
}

private enum DialThresholds {
    static let danger = 0.90
}

enum DialGeometry {
    static let size = CGSize(width: 280, height: 234)
    static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    static let start = 144.0
    static let sweep = 252.0

    static func point(_ center: CGPoint, radius: Double, at fraction: Double) -> CGPoint {
        let radians = (start + fraction * sweep) * .pi / 180
        return CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
    }

    static func arc(_ center: CGPoint, radius: Double, from: Double, to: Double) -> Path {
        Path { path in
            path.addArc(
                center: center, radius: radius,
                startAngle: .degrees(start + sweep * from),
                endAngle: .degrees(start + sweep * to), clockwise: false
            )
        }
    }
}

private struct DialFace: View, Equatable {
    let metric: Metric
    let palette: Palette
    let scale: CGFloat

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scale == rhs.scale && lhs.metric == rhs.metric && lhs.palette.dark == rhs.palette.dark
    }

    var body: some View {
        Canvas { context, _ in
            var context = context
            context.scaleBy(x: scale, y: scale)
            typealias Scale = DialGeometry
            let center = Scale.center
            context.stroke(Scale.arc(center, radius: 104, from: 0, to: 1), with: .color(palette.line), lineWidth: 5)
            context.stroke(Scale.arc(center, radius: 68, from: 0, to: 1), with: .color(palette.line.opacity(0.70)))
            if metric != .memory {
                context.stroke(
                    Scale.arc(center, radius: 104, from: DialThresholds.danger, to: 1),
                    with: .color(palette.redline.opacity(0.68)),
                    style: StrokeStyle(lineWidth: 3, dash: [2, 3])
                )
            }

            for index in 0...40 {
                let value = Double(index) / 40
                let major = index.isMultiple(of: 10)
                let medium = index.isMultiple(of: 2)
                let color: Color
                if metric != .memory && value > DialThresholds.danger {
                    color = palette.redline
                } else {
                    color = major ? palette.secondary : palette.tick
                }
                let tick = Path { path in
                    path.move(to: Scale.point(center, radius: major ? 87 : (medium ? 92 : 95), at: value))
                    path.addLine(to: Scale.point(center, radius: 98, at: value))
                }
                context.stroke(tick, with: .color(color), lineWidth: major ? 1.6 : 1.0)

                if major {
                    context.draw(
                        Text("\(index * 5 / 2)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(color),
                        at: Scale.point(center, radius: 77, at: value)
                    )
                }
            }

            let hub = Path(ellipseIn: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16))
            context.fill(hub, with: .color(palette.line))
            context.stroke(hub, with: .color(palette.tick))
        }
        .accessibilityHidden(true)
    }
}

