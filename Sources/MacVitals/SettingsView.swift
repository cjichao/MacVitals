import SwiftUI

struct SettingsView: View {
    let monitor: SystemMonitor
    let alerts: LoadAlerts
    let setRefreshInterval: (RefreshInterval) -> Void

    @AppStorage(AppPreferenceKey.appearance) private var appearance: DashboardAppearance = .system
    @AppStorage(AppPreferenceKey.menuBarReading) private var menuBarReading: MenuBarReading = .network
    @AppStorage(AppPreferenceKey.trendRange) private var trendRange: TrendRange = .minute

    var body: some View {
        Form {
            Section("监控") {
                Picker("更新频率", selection: Binding(
                    get: { monitor.refreshInterval }, set: setRefreshInterval
                )) {
                    ForEach(RefreshInterval.allCases, id: \.self) { interval in
                        Text(interval.label).tag(interval)
                    }
                }

                Picker("趋势时间范围", selection: $trendRange) {
                    ForEach(TrendRange.allCases, id: \.self) { range in
                        Text(range.label).tag(range)
                    }
                }

                LoadAlertSetting(alerts: alerts)
            }

            Section("显示") {
                Picker("外观", selection: $appearance) {
                    ForEach(DashboardAppearance.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker("菜单栏显示", selection: $menuBarReading) {
                    ForEach(MenuBarReading.allCases, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 350)
        .preferredColorScheme(appearance.colorScheme)
    }
}

struct LoadAlertSetting: View {
    let alerts: LoadAlerts

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("持续高负载提醒", isOn: Binding(
                get: { alerts.enabled },
                set: { enabled in Task { await alerts.setEnabled(enabled) } }
            ))
            .disabled(alerts.authorizing)

            Text(alerts.errorMessage ?? "CPU 或 GPU 超过 90%，或内存压力偏高，持续 30 秒提醒一次。")
                .fixedSize(horizontal: false, vertical: true)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
