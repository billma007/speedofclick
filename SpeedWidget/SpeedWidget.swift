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
    private let appGroupIdentifier = "group.com.billma.speedofclick.shared"
    private let historyDataKey = "speedofclick_historical_data"
    private let widgetTimeWindowKey = "speedofclick_widget_window"

    private enum WidgetWindow: Int {
        case oneHour = 1
        case threeHours = 3
        case twelveHours = 12

        var totalTimeInterval: TimeInterval {
            TimeInterval(rawValue * 3600)
        }

        var stepInterval: TimeInterval {
            switch self {
            case .oneHour:
                return 300
            case .threeHours:
                return 900
            case .twelveHours:
                return 3600
            }
        }

        var title: String {
            switch self {
            case .oneHour:
                return WidgetL10n.text("widget.window.1h")
            case .threeHours:
                return WidgetL10n.text("widget.window.3h")
            case .twelveHours:
                return WidgetL10n.text("widget.window.12h")
            }
        }
    }

    private struct PayloadResult {
        let history: [KeystrokeEntry]
        let totalHits: Int
        let window: WidgetWindow
    }

    private var placeholderData: [KeystrokeEntry] {
        let now = Date()
        return (0..<12).reversed().map { i in
            KeystrokeEntry(time: now.addingTimeInterval(-Double(i) * 3600), value: 0)
        }
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private func parseInt(_ raw: Any?) -> Int? {
        if let intVal = raw as? Int {
            return intVal
        }
        if let numVal = raw as? NSNumber {
            return numVal.intValue
        }
        if let strVal = raw as? String {
            return Int(strVal)
        }
        return nil
    }

    private func parseDouble(_ raw: Any?) -> Double? {
        if let dblVal = raw as? Double {
            return dblVal
        }
        if let intVal = raw as? Int {
            return Double(intVal)
        }
        if let numVal = raw as? NSNumber {
            return numVal.doubleValue
        }
        if let strVal = raw as? String {
            return Double(strVal)
        }
        return nil
    }

    private func resolvedWindow(rawValue: Int?) -> WidgetWindow {
        if let raw = rawValue, let window = WidgetWindow(rawValue: raw) {
            return window
        }

        let defaults = UserDefaults(suiteName: appGroupIdentifier)
        if let stored = defaults?.object(forKey: widgetTimeWindowKey),
           let raw = parseInt(stored),
           let window = WidgetWindow(rawValue: raw) {
            return window
        }

        return .twelveHours
    }

    private func loadFromWidgetPayload() -> PayloadResult? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) else {
            return nil
        }

        let fileURL = groupURL.appendingPathComponent("widget_data.json")
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return nil
        }

        let window = resolvedWindow(rawValue: parseInt(dict[widgetTimeWindowKey]))
        guard let rawArray = dict[historyDataKey] as? [[String: Any]] else {
            return PayloadResult(history: [], totalHits: 0, window: window)
        }

        var parsedHistory: [KeystrokeEntry] = []
        parsedHistory.reserveCapacity(rawArray.count)
        var totalHits = 0

        for item in rawArray {
            guard let timestamp = parseDouble(item["time"]),
                  let value = parseDouble(item["value"]) else {
                continue
            }

            parsedHistory.append(
                KeystrokeEntry(
                    time: Date(timeIntervalSince1970: timestamp),
                    value: value
                )
            )
            totalHits += Int(value.rounded())
        }

        parsedHistory.sort { $0.time < $1.time }
        return PayloadResult(history: parsedHistory, totalHits: totalHits, window: window)
    }

    private func dayStartUTC(for dayKey: String) -> Date? {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        return utcCalendar.date(from: comps)
    }

    private func bucketMapFromDayLog(_ dict: [String: Any]) -> [Int: Int] {
        if let minuteBuckets = dict["minuteBuckets"] as? [String: Any] {
            var result: [Int: Int] = [:]
            for (key, value) in minuteBuckets {
                guard let offset = Int(key), offset >= 0,
                      let count = parseInt(value), count > 0 else {
                    continue
                }
                result[offset, default: 0] += count
            }
            return result
        }

        if let legacyBuckets = dict["buckets"] as? [String: Any] {
            var result: [Int: Int] = [:]
            for (key, value) in legacyBuckets {
                guard let legacyOffset = Int(key), legacyOffset >= 0,
                      let count = parseInt(value), count > 0 else {
                    continue
                }
                let minuteOffset = (legacyOffset / 60) * 60
                result[minuteOffset, default: 0] += count
            }
            return result
        }

        return [:]
    }

    private func fallbackFromLogs(window: WidgetWindow, now: Date) -> PayloadResult {
        let step = window.stepInterval
        let totalWindow = window.totalTimeInterval
        let displayCount = 12

        let snappedNow = floor(now.timeIntervalSince1970 / step) * step
        let currentBucketEnd = Date(timeIntervalSince1970: snappedNow)
        let rangeStart = currentBucketEnd.addingTimeInterval(-totalWindow)

        var bucketTotals = Array(repeating: 0, count: displayCount)

        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) else {
            let history = (0..<displayCount).map { index in
                let bucketEnd = rangeStart.addingTimeInterval(Double(index + 1) * step)
                return KeystrokeEntry(time: bucketEnd, value: 0)
            }
            return PayloadResult(history: history, totalHits: 0, window: window)
        }

        let logDir = groupURL.appendingPathComponent("KeystrokesLogs")
        let dayStart = utcCalendar.startOfDay(for: rangeStart)
        let dayEnd = utcCalendar.startOfDay(for: currentBucketEnd)
        let dayCount = max(0, utcCalendar.dateComponents([.day], from: dayStart, to: dayEnd).day ?? 0)

        for dayOffset in 0...dayCount {
            guard let day = utcCalendar.date(byAdding: .day, value: dayOffset, to: dayStart) else { continue }
            let comps = utcCalendar.dateComponents([.year, .month, .day], from: day)
            guard let year = comps.year, let month = comps.month, let dayValue = comps.day else { continue }
            let dayKey = String(format: "%04d-%02d-%02d", year, month, dayValue)
            let logURL = logDir.appendingPathComponent("\(dayKey).log")

            guard let data = try? Data(contentsOf: logURL),
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let dayStartUTC = dayStartUTC(for: dayKey) else {
                continue
            }

            let minuteBuckets = bucketMapFromDayLog(json)
            for (offset, count) in minuteBuckets where count > 0 {
                let pointTime = dayStartUTC.addingTimeInterval(TimeInterval(offset))
                if pointTime < rangeStart || pointTime >= currentBucketEnd {
                    continue
                }

                let index = Int((pointTime.timeIntervalSince(rangeStart)) / step)
                if index >= 0 && index < displayCount {
                    bucketTotals[index] += count
                }
            }
        }

        let history = (0..<displayCount).map { index in
            let bucketEnd = rangeStart.addingTimeInterval(Double(index + 1) * step)
            return KeystrokeEntry(time: bucketEnd, value: Double(bucketTotals[index]))
        }
        let totalHits = bucketTotals.reduce(0, +)

        return PayloadResult(history: history, totalHits: totalHits, window: window)
    }
    
    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), history: placeholderData, totalRecentHits: 0, timeWindowTitle: WidgetL10n.text("widget.window.12h"))
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ()) {
        completion(SimpleEntry(date: Date(), history: placeholderData, totalRecentHits: 0, timeWindowTitle: WidgetL10n.text("widget.window.12h")))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> ()) {
        let now = Date()
        let payload = loadFromWidgetPayload()
        var result: PayloadResult

        if let payload, !payload.history.isEmpty {
            result = payload
        } else {
            let fallbackWindow = payload?.window ?? resolvedWindow(rawValue: nil)
            result = fallbackFromLogs(window: fallbackWindow, now: now)
        }

        let entry = SimpleEntry(
            date: now,
            history: result.history,
            totalRecentHits: result.totalHits,
            timeWindowTitle: result.window.title
        )
        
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
        .chartPlotStyle { plotArea in
            // Keep plot background transparent to avoid opaque fill artifacts
            // in desktop-selection rendering mode on macOS.
            plotArea.background(Color.clear)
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
                    .containerBackground(for: .widget) {
                        Color(nsColor: .windowBackgroundColor).opacity(0.72)
                    }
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
