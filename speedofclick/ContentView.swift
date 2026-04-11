import SwiftUI
import Charts
import AppKit

/// Sidebar sections for the main application window.
enum SidebarItem: Hashable {
    case dashboard
    case analysis
    case widgetSettings
    case about
}

/// Root container that hosts dashboard, analysis, and settings views.
struct ContentView: View {
    @State private var selectedSidebarItem: SidebarItem? = .dashboard
    
    var body: some View {
        NavigationSplitView {
            List(selection: $selectedSidebarItem) {
                Label(L10n.text("sidebar.dashboard"), systemImage: "chart.xyaxis.line").tag(SidebarItem.dashboard)
                Label(L10n.text("sidebar.analysis"), systemImage: "chart.bar.xaxis").tag(SidebarItem.analysis)
                Label(L10n.text("sidebar.widget_settings"), systemImage: "widget.small").tag(SidebarItem.widgetSettings)
                Label(L10n.text("sidebar.about"), systemImage: "info.circle").tag(SidebarItem.about)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(180)
        } detail: {
            Group {
                if selectedSidebarItem == .dashboard {
                    DashboardView()
                } else if selectedSidebarItem == .analysis {
                    DataAnalysisView()
                } else if selectedSidebarItem == .widgetSettings {
                    WidgetSettingsView()
                } else if selectedSidebarItem == .about {
                    AboutSoftwareView()
                } else {
                    Text(L10n.text("sidebar.select_mode"))
                }
            }
            .frame(minWidth: 540, minHeight: 400)
            .background(VisualEffectView().ignoresSafeArea())
        }
    }
}

/// Configuration view for widget range and data management actions.
struct WidgetSettingsView: View {
    @ObservedObject private var dataManager = TypingDataManager.shared
    @State private var dataActionMessage: String = ""
    @State private var showClearDataConfirm: Bool = false
    @State private var isCheckingUpdate: Bool = false
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(L10n.text("widget.settings.title"))
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text(L10n.text("widget.settings.description"))
                    .foregroundColor(.secondary)
                    .lineSpacing(4)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Divider()
                
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("widget.settings.range_title"))
                        .font(.headline)
                    
                    Picker(L10n.text("widget.settings.time_span"), selection: $dataManager.widgetTimeWindow) {
                        ForEach(WidgetTimeWindow.allCases) { window in
                            Text(window.title).tag(window)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                
                Divider()
                
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("widget.settings.data_management"))
                        .font(.headline)
                        .foregroundColor(.secondary)

                    HStack(spacing: 10) {
                        Button(L10n.text("widget.settings.clear_data")) {
                            showClearDataConfirm = true
                        }
                        .buttonStyle(.borderedProminent)

                        Button(L10n.text("widget.settings.export_data")) {
                            StorageManager.shared.exportData { result in
                                switch result {
                                case .success(let url):
                                    dataActionMessage = L10n.format("widget.settings.export_success", url.lastPathComponent)
                                case .failure(let error):
                                    dataActionMessage = L10n.format("widget.settings.export_failed", error.localizedDescription)
                                }
                            }
                        }
                        .buttonStyle(.bordered)

                        Button(L10n.text("widget.settings.import_data")) {
                            StorageManager.shared.importData { result in
                                switch result {
                                case .success(let fileCount):
                                    TypingDataManager.shared.reloadDataFromStorage()
                                    dataActionMessage = L10n.format("widget.settings.import_success", fileCount)
                                case .failure(let error):
                                    dataActionMessage = L10n.format("widget.settings.import_failed", error.localizedDescription)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    Text(dataActionMessage.isEmpty ? L10n.text("widget.settings.default_hint") : dataActionMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 16)

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("widget.settings.software_updates"))
                        .font(.headline)
                        .foregroundColor(.secondary)

                    HStack(spacing: 10) {
                        Button(isCheckingUpdate ? L10n.text("widget.settings.checking_updates") : L10n.text("widget.settings.check_updates")) {
                            checkForUpdates()
                        }
                        .buttonStyle(.bordered)
                        .disabled(isCheckingUpdate)

                        Text(L10n.format("widget.settings.version", appVersion, appBuild))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(32)
        }
        .alert(L10n.text("widget.settings.clear_confirm_title"), isPresented: $showClearDataConfirm) {
            Button(L10n.text("common.cancel"), role: .cancel) {}
            Button(L10n.text("widget.settings.clear_confirm_action"), role: .destructive) {
                StorageManager.shared.clearAllData { result in
                    switch result {
                    case .success:
                        TypingDataManager.shared.reloadDataFromStorage()
                        dataActionMessage = L10n.text("widget.settings.clear_success")
                    case .failure(let error):
                        dataActionMessage = L10n.format("widget.settings.clear_failed", error.localizedDescription)
                    }
                }
            }
        } message: {
            Text(L10n.text("widget.settings.clear_confirm_message"))
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.3"
    }

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private func checkForUpdates() {
        isCheckingUpdate = true
        UpdateChecker.shared.checkForUpdates { result in
            isCheckingUpdate = false
            switch result {
            case .upToDate:
                dataActionMessage = L10n.format("widget.settings.up_to_date", appVersion)
            case .updateAvailable(let latestVersion, let releaseURL):
                let alert = NSAlert()
                alert.messageText = L10n.text("widget.settings.update_available_title")
                alert.informativeText = L10n.format("widget.settings.update_available_message", latestVersion)
                alert.alertStyle = .informational
                alert.addButton(withTitle: L10n.text("widget.settings.go_to_release"))
                alert.addButton(withTitle: L10n.text("common.cancel"))

                if alert.runModal() == .alertFirstButtonReturn {
                    UpdateChecker.shared.openReleasePage(releaseURL)
                    dataActionMessage = L10n.text("widget.settings.update_opened")
                }
            case .failed(let message):
                dataActionMessage = L10n.format("widget.settings.update_check_failed", message)
            }
        }
    }
}

/// About page for software metadata and author information.
struct AboutSoftwareView: View {
    private let repositoryURL = URL(string: "https://github.com/billma007/speedofclick")!
    private let authorGitHubURL = URL(string: "https://github.com/billma007")!
    private let authorWebsiteURL = URL(string: "https://billma.top")!
    private let authorEmailURL = URL(string: "mailto:ma237103015@126.com")!
    private let licenseURL = URL(string: "https://www.gnu.org/licenses/lgpl-3.0.txt")!
    @State private var showChangelog = false

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.3"
    }

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private var changelogKey: String {
        let normalized = appVersion.replacingOccurrences(of: ".", with: "_")
        return "about.changelog.\(normalized)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                Text("Speed of Click")
                    .font(.title.weight(.bold))

                Text(L10n.text("about.description"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                Text(L10n.format("about.version", appVersion, appBuild))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Link(L10n.text("about.github_project"), destination: repositoryURL)

                Divider()
                    .frame(maxWidth: 700)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("about.author_title"))
                        .font(.headline)

                    Text(L10n.text("about.author_name"))
                        .font(.subheadline.weight(.semibold))

                    Link(L10n.text("about.author_github"), destination: authorGitHubURL)
                    Link(L10n.text("about.author_website"), destination: authorWebsiteURL)
                    Link("ma237103015@126.com", destination: authorEmailURL)
                }
                .frame(maxWidth: 700, alignment: .leading)

                Divider()
                    .frame(maxWidth: 700)

                Text(L10n.text("about.ai_notice"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Text(L10n.text("about.license_notice"))
                            .foregroundStyle(.secondary)
                        Link(L10n.text("about.license_name"), destination: licenseURL)
                    }
                    .font(.footnote)

                    Button(L10n.text("about.changelog_button")) {
                        showChangelog = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 30)
        }
        .sheet(isPresented: $showChangelog) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("about.changelog_title"))
                    .font(.title3.weight(.bold))

                ScrollView {
                    Text(L10n.text(changelogKey))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }

                HStack {
                    Spacer()
                    Button(L10n.text("common.cancel")) {
                        showChangelog = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(minWidth: 520, minHeight: 320)
        }
    }
}

struct DashboardView: View {
    @ObservedObject private var eventMonitor = EventMonitor.shared
    @StateObject private var permissionsManager = PermissionsManager()
    @ObservedObject private var dataManager = TypingDataManager.shared

    private func displayKeyName(_ key: String) -> String {
        if key == "others" {
            return L10n.text("dashboard.key_others")
        }
        return key.uppercased()
    }

    private func isFocusedPoint(_ point: ChartDataPoint) -> Bool {
        guard let focused = dataManager.focusedBucketEnd else { return false }
        return abs(point.time.timeIntervalSince(focused)) < 0.0001
    }

    private func handleBucketDoubleClick(at date: Date) {
        guard let nearest = dataManager.chartData.min(by: {
            abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
        }) else {
            return
        }

        if let latest = dataManager.chartData.last,
           abs(nearest.time.timeIntervalSince(latest.time)) < 0.0001 {
            dataManager.returnToRealtime()
        } else {
            dataManager.focusOnBucketEnding(at: nearest.time)
        }
    }
    
    var body: some View {
        let averageHits = dataManager.chartData.isEmpty
            ? 0
            : dataManager.chartData.reduce(0.0) { $0 + $1.value } / Double(dataManager.chartData.count)

        VStack(spacing: 0) {
            // MARK: Header Controls
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.text("app.title"))
                        .font(.title2)
                        .fontWeight(.bold)

                    Text(L10n.text("dashboard.realtime_speed"))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(dataManager.currentSpeedStr)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(L10n.format("dashboard.count_per_window", L10n.text("common.times_unit"), dataManager.selectedWindow.localizedTitle))
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("(\(dataManager.liveSpeedStr))")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 4)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text("dashboard.top_keys_title"))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        ForEach(0..<3, id: \.self) { index in
                            if index < dataManager.topKeyUsages.count {
                                let usage = dataManager.topKeyUsages[index]
                                Text(
                                    L10n.format(
                                        "dashboard.top_key_line",
                                        index + 1,
                                        displayKeyName(usage.key),
                                        usage.count,
                                        usage.ratio * 100.0
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            } else {
                                Text(L10n.format("dashboard.top_key_placeholder", index + 1))
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(L10n.text("dashboard.time_range"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Picker("", selection: $dataManager.selectedWindow) {
                            ForEach(TimeWindow.allCases) { window in
                                Text(window.localizedTitle).tag(window)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 120)
                    }
                    
                    HStack(spacing: 8) {
                        Text(L10n.text("dashboard.chart_type"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Picker("", selection: $dataManager.chartStyle) {
                            ForEach(ChartStyle.allCases) { style in
                                Text(style.localizedTitle).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }

                    if dataManager.focusedBucketEnd != nil {
                        Button(L10n.text("dashboard.back_to_now")) {
                            dataManager.returnToRealtime()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 16)
            
            // MARK: Realtime Chart
            Chart(dataManager.chartData) { point in
                if dataManager.chartStyle == .line {
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Hits", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [.cyan, .green], startPoint: .leading, endPoint: .trailing))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    
                    AreaMark(
                        x: .value("Time", point.time),
                        y: .value("Hits", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(
                        colors: [.green.opacity(0.25), .cyan.opacity(0.08), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                } else {
                    BarMark(
                        x: .value("Time", point.time),
                        y: .value("Hits", point.value)
                    )
                    .foregroundStyle(
                        isFocusedPoint(point)
                        ? LinearGradient(colors: [.orange.opacity(0.98), .red.opacity(0.92)], startPoint: .bottom, endPoint: .top)
                        : (
                            point.value >= averageHits
                            ? LinearGradient(colors: [.mint.opacity(0.95), .teal.opacity(0.95)], startPoint: .bottom, endPoint: .top)
                            : LinearGradient(colors: [.cyan.opacity(0.95), .blue.opacity(0.85)], startPoint: .bottom, endPoint: .top)
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                RuleMark(y: .value(L10n.text("analysis.avg_label"), averageHits))
                    .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                    .foregroundStyle(Color.green.opacity(0.9))
                    .annotation(position: .top, alignment: .trailing) {
                        Text(L10n.format("dashboard.avg_label", Int(averageHits.rounded())))
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(NSColor.labelColor))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(Color.green.opacity(0.35), lineWidth: 0.8)
                            )
                    }
            }
            .chartXScale(domain: dataManager.windowStart...dataManager.windowEnd)
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .chartXAxis {
                AxisMarks(values: .automatic) { _ in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel()
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture(count: 2)
                                .onEnded { value in
                                    guard let plotFrame = proxy.plotFrame else { return }
                                    let plotRect = geometry[plotFrame]
                                    let relativeX = value.location.x - plotRect.origin.x

                                    guard relativeX >= 0, relativeX <= plotRect.size.width else { return }
                                    guard let tappedDate: Date = proxy.value(atX: relativeX) else { return }

                                    handleBucketDoubleClick(at: tappedDate)
                                }
                        )
                }
            }
            // Animate only when chart data changes to avoid unnecessary layout churn.
            .animation(.easeInOut(duration: 0.2), value: dataManager.chartData)
            .frame(height: 250)
            .padding(.horizontal, 24)
            
            Spacer()
            
            Divider()
            // MARK: Footer Controls
            HStack {
                Toggle(L10n.text("dashboard.auto_start"), isOn: Binding(
                    get: { permissionsManager.isAutoStartEnabled },
                    set: { _ in permissionsManager.toggleAutoStart() }
                ))
                .toggleStyle(.switch)
                
                Spacer()
                
                Button(action: {
                    NSApplication.shared.terminate(nil)
                }) {
                    Text(L10n.text("common.quit"))
                        .foregroundColor(.red)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color(NSColor.controlBackgroundColor))
        }
        .onAppear {
            dataManager.startUpdating()
        }
    }
}

/// Lightweight wrapper around `NSVisualEffectView` for background materials.
struct VisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = .sidebar
        return view
    }
    
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

#Preview {
    ContentView()
}
