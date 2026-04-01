import WidgetKit
import SwiftUI
import Charts

/// Lightweight localization table used by the widget extension target.
private enum WidgetL10n {
    private static let overrideKey = "speedofclick.language.override"
    private static let appGroupIdentifier = "group.com.billma.speedofclick.shared"

    private static let zhHans = [
        "common.times_unit": "次",
        "widget.window.1h": "最近 1 小时",
        "widget.window.3h": "最近 3 小时",
        "widget.window.12h": "最近 12 小时",
        "widget.average": "均值 %d",
        "analysis.avg_label": "平均值",
        "widget.display_name": "打字速度小组件",
        "widget.description": "显示最近时段键盘敲击趋势"
    ]

    private static let enUS = [
        "common.times_unit": "hits",
        "widget.window.1h": "Last 1 Hour",
        "widget.window.3h": "Last 3 Hours",
        "widget.window.12h": "Last 12 Hours",
        "widget.average": "Avg %d",
        "analysis.avg_label": "Average",
        "widget.display_name": "Typing Speed Widget",
        "widget.description": "Shows recent keyboard activity trends"
    ]

    private static let frFR = [
        "common.times_unit": "frappes",
        "widget.window.1h": "Derniere 1 heure",
        "widget.window.3h": "Dernieres 3 heures",
        "widget.window.12h": "Dernieres 12 heures",
        "widget.average": "Moy %d",
        "analysis.avg_label": "Moyenne",
        "widget.display_name": "Widget Vitesse de Frappe",
        "widget.description": "Affiche les tendances recentes de frappe"
    ]

    private static func normalizedLanguageCode(_ raw: String) -> String? {
        let value = raw.lowercased()
        if value == "zh" || value.hasPrefix("zh-hans") || value.hasPrefix("zh-hant") || value.hasPrefix("zh") {
            return "zh"
        }
        if value == "fr" || value.hasPrefix("fr") {
            return "fr"
        }
        if value == "en" || value.hasPrefix("en") {
            return "en"
        }
        return nil
    }

    private static func effectiveLanguageCode() -> String {
        if let overrideRaw = UserDefaults(suiteName: appGroupIdentifier)?.string(forKey: overrideKey),
           overrideRaw != "system",
           let mapped = normalizedLanguageCode(overrideRaw) {
            return mapped
        }

        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        if preferred.hasPrefix("zh-hans") || preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh") {
            return "zh"
        }
        if preferred.hasPrefix("fr") {
            return "fr"
        }
        return "en"
    }

    private static var table: [String: String] {
        switch effectiveLanguageCode() {
        case "zh": return zhHans
        case "fr": return frFR
        default:
            break
        }
        return enUS
    }

    static func text(_ key: String) -> String {
        table[key] ?? enUS[key] ?? key
    }

    static func format(_ key: String, _ args: CVarArg...) -> String {
        let template = text(key)
        return String(format: template, locale: Locale.current, arguments: args)
    }
}

struct KeystrokeEntry: Identifiable, Equatable {
    let id = UUID()
    let time: Date
    let value: Double
}

struct SimpleEntry: TimelineEntry {
    let date: Date
    let history: [KeystrokeEntry]
    let totalRecentHits: Int
    let timeWindowTitle: String
}

struct Provider: TimelineProvider {
    private var placeholderData: [KeystrokeEntry] {
        let now = Date()
        return (0..<12).reversed().map { i in
            KeystrokeEntry(time: now.addingTimeInterval(-Double(i) * 3600), value: 0)
        }
    }
    
    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), history: placeholderData, totalRecentHits: 0, timeWindowTitle: WidgetL10n.text("widget.window.12h"))
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ()) {
        completion(SimpleEntry(date: Date(), history: placeholderData, totalRecentHits: 0, timeWindowTitle: WidgetL10n.text("widget.window.12h")))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> ()) {
        var parsedHistory: [KeystrokeEntry] = []
        var totalHits: Int = 0
        var windowTitle = WidgetL10n.text("widget.window.12h")
        
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.billma.speedofclick.shared") {
            let fileURL = groupURL.appendingPathComponent("widget_data.json")
            if let data = try? Data(contentsOf: fileURL) {
                if let dict = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                    if let rawArray = dict["speedofclick_historical_data"] as? [[String: Any]] {
                        for item in rawArray {
                            if let timeStampNum = item["time"] as? NSNumber,
                               let valNum = item["value"] as? NSNumber {
                                parsedHistory.append(KeystrokeEntry(time: Date(timeIntervalSince1970: timeStampNum.doubleValue), value: valNum.doubleValue))
                                totalHits += Int(valNum.doubleValue)
                            }
                        }
                    }
                    
                    if let windowRaw = dict["speedofclick_widget_window"] as? Int, windowRaw != 0 {
                        if windowRaw == 1 { windowTitle = WidgetL10n.text("widget.window.1h") }
                        else if windowRaw == 3 { windowTitle = WidgetL10n.text("widget.window.3h") }
                        else if windowRaw == 12 { windowTitle = WidgetL10n.text("widget.window.12h") }
                    }
                }
            }
        }
        
        if parsedHistory.isEmpty || parsedHistory.count == 1 {
            // Provide stable fallback data for empty or malformed payloads.
            let now = Date()
            parsedHistory = (0..<12).reversed().map { i in
                KeystrokeEntry(time: now.addingTimeInterval(-Double(i) * 3600), value: 0)
            }
        }
        
        // Charts expect chronological ordering for consistent axes.
        parsedHistory.sort { $0.time < $1.time }
        
        let entry = SimpleEntry(date: Date(), history: parsedHistory, totalRecentHits: totalHits, timeWindowTitle: windowTitle)
        
        // Request periodic refresh as a fallback to manual timeline reloads.
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
    }
}

struct SpeedWidgetEntryView : View {
    private struct IndexedKeystroke: Identifiable {
        let id: Int
        let index: Int
        let time: Date
        let value: Double
    }

    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var chartHistory: [IndexedKeystroke] {
        let rawHistory: [KeystrokeEntry]
        if family == .systemSmall {
            rawHistory = Array(entry.history.suffix(7))
        } else {
            rawHistory = entry.history
        }

        return rawHistory.enumerated().map { offset, item in
            IndexedKeystroke(id: offset, index: offset, time: item.time, value: item.value)
        }
    }

    private var xAxisIndices: [Int] {
        let step = family == .systemSmall ? 3 : 6
        var values = Array(stride(from: 0, to: chartHistory.count, by: step))
        if values.isEmpty, !chartHistory.isEmpty {
            values = [0]
        }
        return values
    }

    private var averageHits: Double {
        guard !chartHistory.isEmpty else { return 0 }
        let total = chartHistory.reduce(0.0) { $0 + $1.value }
        return total / Double(chartHistory.count)
    }

    private func roundedEvenUpperBound(for maxValue: Double) -> Double {
        // Keep a readable two-significant-digit ceiling with an even-step constraint.
        let safeMax = max(maxValue, 0)
        if safeMax <= 10 {
            return 10
        }

        let digitCount = Int(floor(log10(safeMax))) + 1
        let unitPower = max(0, digitCount - 2)
        let unit = pow(10, Double(unitPower))

        var twoDigit = Int(ceil(safeMax / unit))
        if twoDigit % 2 != 0 {
            twoDigit += 1
        }

        return max(10, Double(twoDigit) * unit)
    }

    var body: some View {
        let maxHits = chartHistory.map { $0.value }.max() ?? 0
        let yDomainUpper = roundedEvenUpperBound(for: maxHits)
        let yDomainHalf = yDomainUpper / 2

        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.timeWindowTitle)
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)

                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(entry.totalRecentHits)")
                                    .font(.headline)
                                    .fontWeight(.bold)
                                    .fontDesign(.rounded)
                                Text(WidgetL10n.text("common.times_unit"))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            Text(WidgetL10n.format("widget.average", Int(averageHits.rounded())))
                                .font(.caption2)
                                .foregroundColor(.green)
                        }

                        Spacer()
                        Image(systemName: "keyboard")
                            .foregroundColor(.accentColor)
                            .font(.body)
                            .opacity(0.85)
                    }

                    chartView(yDomainUpper: yDomainUpper, yDomainHalf: yDomainHalf)
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    chartView(yDomainUpper: yDomainUpper, yDomainHalf: yDomainHalf)

                    VStack(alignment: .trailing, spacing: 4) {
                        Text(entry.timeWindowTitle)
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.trailing)

                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(entry.totalRecentHits)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .fontDesign(.rounded)
                            Text(WidgetL10n.text("common.times_unit"))
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(.secondary)
                        }

                        Text(WidgetL10n.format("widget.average", Int(averageHits.rounded())))
                            .font(.caption2)
                            .foregroundColor(.green)

                        Image(systemName: "keyboard")
                            .foregroundColor(.accentColor)
                            .font(.title3)
                            .opacity(0.85)

                        Spacer(minLength: 0)
                    }
                    .frame(width: 92, alignment: .trailing)
                }
            }
        }
        .padding()
    }

    private func chartView(yDomainUpper: Double, yDomainHalf: Double) -> some View {
        Chart {
            ForEach(chartHistory) { point in
                BarMark(
                    x: .value("Index", point.index),
                    y: .value("Hits", point.value),
                    width: .fixed(family == .systemMedium ? 7 : 6)
                )
                .foregroundStyle(
                    point.value >= averageHits
                    ? LinearGradient(colors: [Color.green.opacity(0.95), Color.teal], startPoint: .bottom, endPoint: .top)
                    : LinearGradient(colors: [Color.cyan.opacity(0.95), Color.blue.opacity(0.85)], startPoint: .bottom, endPoint: .top)
                )
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }

            RuleMark(y: .value(WidgetL10n.text("analysis.avg_label"), averageHits))
                .foregroundStyle(Color.green)
                .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
        }
        .chartXScale(domain: -0.5...Double(max(0, chartHistory.count - 1)) + 0.5)
        .chartYScale(domain: 0...yDomainUpper)
        .chartXAxis {
            AxisMarks(values: xAxisIndices) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
                AxisTick()
                AxisValueLabel {
                    if let idx = value.as(Int.self), idx >= 0, idx < chartHistory.count {
                        Text(chartHistory[idx].time, format: .dateTime.hour().minute())
                            .font(.system(size: family == .systemSmall ? 7 : 8))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [yDomainHalf, yDomainUpper]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.45))
                AxisValueLabel {
                    if let y = value.as(Double.self) {
                        Text("\(Int(y))")
                            .font(.system(size: family == .systemSmall ? 8 : 9))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SpeedWidget: Widget {
    let kind: String = "SpeedWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            if #available(macOS 14.0, *) {
                SpeedWidgetEntryView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                SpeedWidgetEntryView(entry: entry)
                    .padding()
                    .background(Color.black.opacity(0.5))
            }
        }
        .configurationDisplayName(WidgetL10n.text("widget.display_name"))
        .description(WidgetL10n.text("widget.description"))
        .supportedFamilies([.systemMedium, .systemSmall]) 
    }
}
