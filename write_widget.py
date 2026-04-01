import os

content = """import WidgetKit
import SwiftUI
import Charts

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
    private var mockData: [KeystrokeEntry] {
        let now = Date()
        return (0..<12).reversed().map { i in
            KeystrokeEntry(time: now.addingTimeInterval(-Double(i) * 3600), value: Double.random(in: 100...3000))
        }
    }
    
    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), history: mockData, totalRecentHits: 18420, timeWindowTitle: "过去 12 小时内")
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ()) {
        completion(SimpleEntry(date: Date(), history: mockData, totalRecentHits: 18420, timeWindowTitle: "过去 12 小时内"))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> ()) {
        let defaults = UserDefaults(suiteName: "group.com.billma.speedofclick.shared")
        var parsedHistory: [KeystrokeEntry] = []
        var totalHits: Int = 0
        
        if let rawArray = defaults?.array(forKey: "speedofclick_historical_data") as? [[String: Any]] {
            for dict in rawArray {
                if let timeStampNum = dict["time"] as? NSNumber,
                   let valNum = dict["value"] as? NSNumber {
                    parsedHistory.append(KeystrokeEntry(time: Date(timeIntervalSince1970: timeStampNum.doubleValue), value: valNum.doubleValue))
                    totalHits += Int(valNum.doubleValue)
                }
            }
        }
        
        if parsedHistory.isEmpty {
            parsedHistory = [KeystrokeEntry(time: Date(), value: 0)]
        }
        
        var windowTitle = "最近一次统计"
        if let windowRaw = defaults?.integer(forKey: "speedofclick_widget_window"), windowRaw != 0 {
            if windowRaw == 1 { windowTitle = "过去 1 小时内" }
            else if windowRaw == 3 { windowTitle = "过去 3 小时内" }
            else if windowRaw == 12 { windowTitle = "过去 12 小时内" }
        }
        
        // Ensure chronological order
        parsedHistory.sort { $0.time < $1.time }
        
        let entry = SimpleEntry(date: Date(), history: parsedHistory, totalRecentHits: totalHits, timeWindowTitle: windowTitle)
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
    }
}

struct SpeedWidgetEntryView : View {
    var entry: Provider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.timeWindowTitle)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                    
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\\(entry.totalRecentHits)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .fontDesign(.rounded)
                        Text("次").font(.caption).fontWeight(.medium).foregroundColor(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "keyboard")
                    .foregroundColor(.accentColor)
                    .font(.title2)
                    .opacity(0.8)
            }
            
            Chart(entry.history) { point in
                BarMark(
                    x: .value("Time", point.time),
                    y: .value("Hits", point.value)
                )
                .foregroundStyle(Color.accentColor.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding()
    }
}

struct SpeedWidget: Widget {
    let kind: String = "SpeedWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            if #available(macOS 14.0, *) {
                SpeedWidgetEntryView(entry: entry)
                    .containerBackground(Color(NSColor.windowBackgroundColor), for: .widget)
            } else {
                SpeedWidgetEntryView(entry: entry)
                    .background(Color(NSColor.windowBackgroundColor))
            }
        }
        .configurationDisplayName("极速测键 历史")
        .description("在桌面上展示宏观的键盘使用情况。")
        .supportedFamilies([.systemMedium, .systemSmall]) 
    }
}
"""

with open("/Users/billma007/project/speedofclick/speedofclick/SpeedWidget/SpeedWidget.swift", "w") as f:
    f.write(content)
