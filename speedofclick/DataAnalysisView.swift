import SwiftUI
import Charts

/// One rendered bar in the analysis chart.
struct AnalysisDataPoint: Identifiable {
    let id = UUID()
    let timeLabel: String
    let index: Int
    let value: Int
}

private struct AnalysisSnapshot {
    let chartData: [AnalysisDataPoint]
    let totalHits: Int
    let avgHits: Double
    let maxHits: Int
}

/// Historical analysis view that supports day and week aggregations.
struct DataAnalysisView: View {
    /// View mode flag: `0` for day mode, `1` for week mode.
    @State private var viewMode: Int = 0
    @State private var referenceDate: Date = Date()
    @State private var chartData: [AnalysisDataPoint] = []
    
    @State private var totalHits: Int = 0
    @State private var avgHits: Double = 0
    @State private var maxHits: Int = 0
    @State private var isCalculating = false
    @State private var loadRequestId = UUID()
    @State private var dailyCache: [String: AnalysisSnapshot] = [:]
    @State private var weeklyCache: [String: AnalysisSnapshot] = [:]
    
    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        if viewMode == 0 {
            if Calendar.current.isDateInToday(referenceDate) { return L10n.text("analysis.today") }
            formatter.setLocalizedDateFormatFromTemplate("MMMd")
            return formatter.string(from: referenceDate)
        } else {
            let calendar = Calendar.current
            let start = calendar.dateInterval(of: .weekOfYear, for: referenceDate)?.start ?? referenceDate
            let end = calendar.date(byAdding: .day, value: 6, to: start)!
            formatter.setLocalizedDateFormatFromTemplate("MMMd")
            return "\(formatter.string(from: start)) - \(formatter.string(from: end))"
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // MARK: Header Controls
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewMode == 0 ? L10n.text("analysis.daily_title") : L10n.text("analysis.weekly_title"))
                        .font(.headline)
                        .foregroundColor(.secondary)
                    
                    Text("\(totalHits) \(L10n.text("common.times_unit"))")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 12) {
                    Picker(L10n.text("analysis.mode"), selection: $viewMode) {
                        Text(L10n.text("analysis.day")).tag(0)
                        Text(L10n.text("analysis.week")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 120)
                    .onChange(of: viewMode) { _, _ in
                        referenceDate = Date()
                        loadData()
                    }
                    
                    HStack(spacing: 8) {
                        Button(action: { changeDate(by: -1) }) { Image(systemName: "chevron.left") }
                        Text(dateLabel)
                            .frame(minWidth: 90, alignment: .center)
                            .font(.subheadline.bold())
                        Button(action: { changeDate(by: 1) }) { Image(systemName: "chevron.right") }
                            .disabled(Calendar.current.isDateInToday(referenceDate) && viewMode == 0)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(8)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            
            // MARK: Summary Line
            HStack {
                Spacer()
                Text(L10n.format("analysis.avg", Int(avgHits), L10n.text("common.times_unit")))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
            }
            .padding(.horizontal, 24)
            
            // MARK: Chart
            VStack {
                if chartData.isEmpty && !isCalculating {
                    Text(L10n.text("analysis.no_data"))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Chart(chartData) { point in
                        BarMark(
                            x: .value("指标", point.index),
                            y: .value("实际", point.value)
                        )
                        .foregroundStyle(
                            Double(point.value) >= avgHits
                            ? LinearGradient(colors: [.mint.opacity(0.95), .teal.opacity(0.95)], startPoint: .bottom, endPoint: .top)
                            : LinearGradient(colors: [.cyan.opacity(0.95), .blue.opacity(0.85)], startPoint: .bottom, endPoint: .top)
                        )
                        .cornerRadius(4)
                        
                        RuleMark(
                            y: .value(L10n.text("analysis.avg_label"), avgHits)
                        )
                        .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                        .foregroundStyle(Color.green.opacity(0.9))
                        .annotation(position: .top, alignment: .trailing) {
                            Text(L10n.format("analysis.avg_label", Int(avgHits.rounded())))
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
                    .chartXAxis {
                        AxisMarks(values: chartData.map { $0.index }) { value in
                            if let index = value.as(Int.self), let point = chartData.first(where: { $0.index == index }) {
                                if !point.timeLabel.isEmpty {
                                    AxisValueLabel {
                                        Text(point.timeLabel)
                                            .font(.caption2)
                                    }
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing)
                    }
                }
            }
            .frame(height: 240)
            .padding()
            .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
            .cornerRadius(12)
            .padding(.horizontal, 24)
            
            Spacer()
        }
        .onAppear {
            loadData()
        }
    }
    
    private func changeDate(by offset: Int) {
        if viewMode == 0 {
            referenceDate = Calendar.current.date(byAdding: .day, value: offset, to: referenceDate) ?? referenceDate
        } else {
            referenceDate = Calendar.current.date(byAdding: .weekOfYear, value: offset, to: referenceDate) ?? referenceDate
        }
        loadData()
    }
    
    private func loadData() {
        let requestId = UUID()
        loadRequestId = requestId

        if viewMode == 0 {
            loadDailyData(for: referenceDate, requestId: requestId)
        } else {
            loadWeeklyData(for: referenceDate, requestId: requestId)
        }
    }

    private func applySnapshot(_ snapshot: AnalysisSnapshot, animate: Bool) {
        if animate {
            withAnimation(.easeInOut(duration: 0.2)) {
                chartData = snapshot.chartData
                totalHits = snapshot.totalHits
                avgHits = snapshot.avgHits
                maxHits = snapshot.maxHits
            }
        } else {
            chartData = snapshot.chartData
            totalHits = snapshot.totalHits
            avgHits = snapshot.avgHits
            maxHits = snapshot.maxHits
        }
        isCalculating = false
    }

    private func dayCacheKey(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func weekCacheKey(for date: Date) -> String {
        let calendar = Calendar.current
        let week = calendar.component(.weekOfYear, from: date)
        let year = calendar.component(.yearForWeekOfYear, from: date)
        return "\(year)-W\(week)"
    }
    
    private func loadDailyData(for date: Date, requestId: UUID) {
        let key = dayCacheKey(for: date)
        if let snapshot = dailyCache[key] {
            applySnapshot(snapshot, animate: false)
            return
        }

        isCalculating = true
        DispatchQueue.global(qos: .userInitiated).async {
            let calendar = Calendar.current
            let startOfDay = calendar.startOfDay(for: date)
            let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
            
            let strokes = StorageManager.shared.fetchKeystrokes(from: startOfDay, to: endOfDay)
            
            var hourlyCounts = [Int](repeating: 0, count: 24)
            for s in strokes {
                let h = calendar.component(.hour, from: s)
                if h >= 0 && h < 24 {
                    hourlyCounts[h] += 1
                }
            }
            
            var points: [AnalysisDataPoint] = []
            for i in 0..<24 {
                let label = (i % 6 == 0) ? L10n.format("analysis.hour_suffix", i) : ""
                points.append(AnalysisDataPoint(timeLabel: label, index: i, value: hourlyCounts[i]))
            }
            
            let total = hourlyCounts.reduce(0, +)
            let avg = Double(total) / 24.0
            let maxV = hourlyCounts.max() ?? 0
            let snapshot = AnalysisSnapshot(chartData: points, totalHits: total, avgHits: avg, maxHits: maxV)
            
            DispatchQueue.main.async {
                guard self.loadRequestId == requestId else { return }
                self.dailyCache[key] = snapshot
                self.applySnapshot(snapshot, animate: true)
            }
        }
    }
    
    private func loadWeeklyData(for date: Date, requestId: UUID) {
        let key = weekCacheKey(for: date)
        if let snapshot = weeklyCache[key] {
            applySnapshot(snapshot, animate: false)
            return
        }

        isCalculating = true
        DispatchQueue.global(qos: .userInitiated).async {
            let calendar = Calendar.current
            let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
            let endOfWeek = calendar.date(byAdding: .day, value: 7, to: startOfWeek)!
            
            let strokes = StorageManager.shared.fetchKeystrokes(from: startOfWeek, to: endOfWeek)
            
            var dailyCounts = [Int](repeating: 0, count: 7)
            let formatter = DateFormatter()
            formatter.locale = Locale.current
            let weekdays = formatter.shortWeekdaySymbols ?? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            
            var points: [AnalysisDataPoint] = []
            for i in 0..<7 {
                let d = calendar.date(byAdding: .day, value: i, to: startOfWeek)!
                let w = calendar.component(.weekday, from: d)
                points.append(AnalysisDataPoint(timeLabel: weekdays[max(0, min(weekdays.count - 1, w - 1))], index: i, value: 0))
            }
            
            for s in strokes {
                let daysSinceStart = calendar.dateComponents([.day], from: startOfWeek, to: s).day ?? 0
                if daysSinceStart >= 0 && daysSinceStart < 7 {
                    dailyCounts[daysSinceStart] += 1
                }
            }
            
            for i in 0..<7 {
                points[i] = AnalysisDataPoint(timeLabel: points[i].timeLabel, index: points[i].index, value: dailyCounts[i])
            }
            
            let total = dailyCounts.reduce(0, +)
            let avg = Double(total) / 7.0
            let maxV = dailyCounts.max() ?? 0
            let snapshot = AnalysisSnapshot(chartData: points, totalHits: total, avgHits: avg, maxHits: maxV)
            
            DispatchQueue.main.async {
                guard self.loadRequestId == requestId else { return }
                self.weeklyCache[key] = snapshot
                self.applySnapshot(snapshot, animate: true)
            }
        }
    }
}
