import SwiftUI

struct Dashboard: View {
    @AppStorage(AppPreferenceKey.appearance) private var appearance: DashboardAppearance = .system
    @AppStorage(AppPreferenceKey.menuBarReading) private var menuBarReading: MenuBarReading = .network
    @State private var showsSummary = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openSettings) private var openSettings
    @Environment(SystemMonitor.self) private var monitor
    @Environment(LoadAlerts.self) private var alerts
    private var palette: Palette { Palette(dark: colorScheme == .dark) }

    var body: some View {
        let latest = monitor.latest
        GeometryReader { geometry in
            let layout = DashboardLayout(size: geometry.size)
            VStack(spacing: layout.spacing) {
                header
                HStack(spacing: layout.spacing) {
                    ForEach(Metric.allCases, id: \.self) { metric in
                        InstrumentCard(metric: metric, sample: latest, coreCount: monitor.coreCount,
                                       palette: palette, dialScale: layout.dialScale)
                    }
                }
                TrendPanel(samples: monitor.samples, processHistory: monitor.processHistory,
                           palette: palette, plotHeight: layout.plotHeight)
                footer
            }
            .padding(.horizontal, layout.sideInset)
            .padding(.top, 12 + layout.extraVerticalInset)
            .padding(.bottom, 14 + layout.extraVerticalInset)
            .frame(width: layout.width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background {
            ZStack {
                palette.background
                RadialGradient(
                    colors: [palette.cpu.opacity(palette.dark ? 0.10 : 0.07), .clear],
                    center: .topLeading, startRadius: 10, endRadius: 670
                )
                RadialGradient(
                    colors: [palette.memory.opacity(palette.dark ? 0.065 : 0.06), .clear],
                    center: .topTrailing, startRadius: 0, endRadius: 570
                )
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(palette.ink)
        .preferredColorScheme(appearance.colorScheme)
    }

    private var header: some View {
        HStack(spacing: 13) {
            brandMark

            VStack(alignment: .leading, spacing: 1) {
                Text("MacVitals")
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-1.2)
                Text("本机性能仪表")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }
            .fixedSize()
            SystemOverview(palette: palette)
            Button { showsSummary.toggle() } label: { status }
                .buttonStyle(.plain)
                .help("打开监控简报")
                .accessibilityHint("打开监控简报")
                .popover(isPresented: $showsSummary, arrowEdge: .bottom) {
                    MonitorMenu(monitor: monitor, alerts: alerts, reading: $menuBarReading, inMenuBar: false)
                }
            appearanceMenu
            Button {
                openSettings()
            } label: {
                Label("设置", systemImage: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 9)
                    .frame(minHeight: 26)
                    .background(palette.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line) }
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
        .frame(height: 52)
    }

    private var brandMark: some View {
        let tile = RoundedRectangle(cornerRadius: 12)
        return Path { pulse in
            pulse.addLines([
                CGPoint(x: 1.5, y: 10), CGPoint(x: 7.5, y: 10), CGPoint(x: 10.5, y: 6),
                CGPoint(x: 14, y: 16.5), CGPoint(x: 18, y: 3.5), CGPoint(x: 21.5, y: 10),
                CGPoint(x: 26.5, y: 10),
            ])
        }
        .stroke(Color(rgb: 0x7AE4E3), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
        .frame(width: 28, height: 20)
        .frame(width: 46, height: 46)
        .background(
            LinearGradient(colors: [Color(rgb: 0x243B4D), Color(rgb: 0x101E2E)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: tile
        )
        .overlay { tile.strokeBorder(.white.opacity(0.12)) }
        .accessibilityHidden(true)
    }

    private var appearanceMenu: some View {
        Menu {
            Picker("外观", selection: $appearance) {
                ForEach(DashboardAppearance.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("外观", systemImage: "circle.lefthalf.filled")
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("当前外观：\(appearance.title)")
    }

    private var status: some View {
        let samples = monitor.samples
        let available = Metric.allCases.filter { $0.value(in: samples.last) != nil }.count
        let state: (label: String, color: Color) = if samples.isEmpty ||
            (samples.count == 1 && available > 0 && samples.last?.cpu == nil) {
            ("采样中", palette.secondary)
        } else if available == Metric.allCases.count {
            ("实时监测", palette.live)
        } else if available > 0 {
            ("部分数据不可用", palette.memory)
        } else {
            ("暂时无法采集", palette.memory)
        }
        return HStack(spacing: 8) {
            Circle()
                .fill(state.color)
                .frame(width: 6, height: 6)
                .shadow(color: state.color.opacity(0.55), radius: 5)
                .accessibilityHidden(true)
            Text(state.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(state.color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(state.color.opacity(0.08), in: Capsule())
        .overlay { Capsule().strokeBorder(state.color.opacity(0.23)) }
    }

    private var footer: some View {
        HStack {
            Label(monitor.refreshInterval.label, systemImage: "clock")
            Spacer()
            Text("CPU · GPU · RAM")
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(palette.secondary)
        .padding(.horizontal, 2)
    }
}

private struct DashboardLayout {
    let width: CGFloat
    let sideInset: CGFloat
    let extraVerticalInset: CGFloat
    let spacing: CGFloat
    let dialScale: CGFloat
    let plotHeight: CGFloat

    init(size: CGSize) {
        width = min(size.width, 1920)
        sideInset = min(44, max(26, width * 0.025))
        let extraHeight = max(0, size.height - 664)
        extraVerticalInset = min(12, extraHeight * 0.05)
        spacing = 14 + min(8, extraHeight * 0.045)
        let extraPanelHeight = max(0, extraHeight - 2 * extraVerticalInset - 3 * (spacing - 14))

        let cardWidth = (width - 2 * (sideInset + spacing)) / 3
        let widthScale = (cardWidth - 2 * InstrumentCard.sideInset) / DialGeometry.size.width
        let heightScale = 1 + 0.56 * extraPanelHeight / DialGeometry.size.height
        dialScale = max(1, min(widthScale, heightScale, 2))
        plotHeight = 69 + extraPanelHeight - (dialScale - 1) * DialGeometry.size.height
    }
}

enum DashboardAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum Metric: CaseIterable {
    case cpu, gpu, memory

    var title: String {
        switch self {
        case .cpu: "处理器"
        case .gpu: "图形处理器"
        case .memory: "内存"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "display"
        case .memory: "memorychip"
        }
    }

    var abbreviation: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "RAM"
        }
    }

    func value(in sample: TelemetrySample?) -> Double? {
        switch self {
        case .cpu: sample?.cpu
        case .gpu: sample?.gpu?.fraction
        case .memory: sample?.memory?.fraction
        }
    }

    func accent(in palette: Palette) -> Color {
        switch self {
        case .cpu: palette.cpu
        case .gpu: palette.gpu
        case .memory: palette.memory
        }
    }
}

struct Palette {
    let dark: Bool
    var background: Color { dark ? Color(rgb: 0x0B1018) : Color(rgb: 0xEDF2F6) }
    var panel: Color { dark ? Color(rgb: 0x151E2A) : Color(rgb: 0xFFFFFF) }
    var panelBottom: Color { dark ? Color(rgb: 0x101721) : Color(rgb: 0xF5F8FB) }
    var face: Color { dark ? Color(rgb: 0x0B111B) : Color(rgb: 0xEFF4F7) }
    var ink: Color { dark ? Color(rgb: 0xF1F5FA) : Color(rgb: 0x172433) }
    var secondary: Color { dark ? Color(rgb: 0xA0AEC0) : Color(rgb: 0x48596D) }
    var line: Color { dark ? Color(rgb: 0x293849) : Color(rgb: 0xCDD9E4) }
    var tick: Color { dark ? Color(rgb: 0x536579) : Color(rgb: 0x788DA1) }
    var cpu: Color { dark ? Color(rgb: 0x58E5F2) : Color(rgb: 0x007D8F) }
    var memory: Color { dark ? Color(rgb: 0xFFB45F) : Color(rgb: 0x985000) }
    var gpu: Color { dark ? Color(rgb: 0xBDABFF) : Color(rgb: 0x6850B8) }
    var live: Color { dark ? Color(rgb: 0x78E6AD) : Color(rgb: 0x14724B) }
    var warning: Color { dark ? Color(rgb: 0xFFD15C) : Color(rgb: 0x8C6100) }
    var redline: Color { dark ? Color(rgb: 0xEF7A75) : Color(rgb: 0xAE4844) }
}

extension Color {
    fileprivate init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }
}

extension View {
    func instrumentPanel(_ palette: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return self
            .background(
                LinearGradient(colors: [palette.panel, palette.panelBottom], startPoint: .top, endPoint: .bottom),
                in: shape
            )
            .overlay { shape.strokeBorder(palette.line) }
            .shadow(color: .black.opacity(palette.dark ? 0.24 : 0.075), radius: 10, x: 0, y: 5)
    }
}
