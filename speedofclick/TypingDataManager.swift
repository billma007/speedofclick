import Foundation
import SwiftUI
import Combine

import WidgetKit

/// Time window options used by the realtime dashboard.
enum TimeWindow: String, CaseIterable, Identifiable {
    case sec10 = "sec10"
    case sec30 = "sec30"
    case min1 = "min1"
    case min5 = "min5"
    case min10 = "min10"
    case min30 = "min30"
    case hour1 = "hour1"
    
    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .sec10: return L10n.text("timewindow.sec10")
        case .sec30: return L10n.text("timewindow.sec30")
        case .min1: return L10n.text("timewindow.min1")
        case .min5: return L10n.text("timewindow.min5")
        case .min10: return L10n.text("timewindow.min10")
        case .min30: return L10n.text("timewindow.min30")
        case .hour1: return L10n.text("timewindow.hour1")
        }
    }
    
    /// Bucket width used for both chart aggregation and window stepping.
    var timeInterval: TimeInterval {
        switch self {
        case .sec10: return 10
        case .sec30: return 30
        case .min1: return 60
        case .min5: return 300
        case .min10: return 600
        case .min30: return 1800
        case .hour1: return 3600
        }
    }
}

enum ChartStyle: String, CaseIterable, Identifiable {
    case line = "line"
    case bar = "bar"
    
    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .line: return L10n.text("chart.line")
        case .bar: return L10n.text("chart.bar")
        }
    }
}

struct ChartDataPoint: Identifiable, Equatable {
    var id: Double { time.timeIntervalSince1970 }
    let time: Date
    let value: Double
}

struct TopKeyUsage: Identifiable, Equatable {
    var id: String { key }
    let key: String
    let count: Int
    let ratio: Double
}

/// Central state store for realtime metrics, chart points, and widget snapshots.
class TypingDataManager: ObservableObject {
    static let shared = TypingDataManager()
    
    @Published var currentSpeedStr: String = "0"
    @Published var liveSpeedStr: String = "0 KPM"
    @Published var chartData: [ChartDataPoint] = []
    @Published var topKeyUsages: [TopKeyUsage] = []
    @Published var focusedBucketEnd: Date? = nil
    
    @Published var selectedWindow: TimeWindow = .min1 {
        didSet {
            // Recompute immediately after window changes to keep axes aligned.
            self.tick()
        }
    }
    @Published var chartStyle: ChartStyle = .bar
    
    @Published var windowStart: Date = Date()
    @Published var windowEnd: Date = Date()
    
    @Published var widgetTimeWindow: WidgetTimeWindow = .twelveHours {
        didSet {
            let customDefaults = UserDefaults(suiteName: SharedConstants.appGroupIdentifier)
            customDefaults?.set(widgetTimeWindow.rawValue, forKey: SharedConstants.widgetTimeWindowKey)
            self.lastWidgetSyncDate = Date.distantPast
            self.tick()
        }
    }
    
    private var rawKeystrokes: [Date] = []
    private var timerCancellable: AnyCancellable?
    
    /// Maximum number of points shown in the dashboard chart.
    private let displayBarCount = 30
    
    private let dataQueue = DispatchQueue(label: "com.speedofclick.dataQueue", qos: .userInteractive)
    
    private init() {
        let customDefaults = UserDefaults(suiteName: SharedConstants.appGroupIdentifier)
        if let savedValue = customDefaults?.integer(forKey: SharedConstants.widgetTimeWindowKey),
           let window = WidgetTimeWindow(rawValue: savedValue) {
            self.widgetTimeWindow = window
        }
        
        let now = Date()
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now)!
        let pastData = StorageManager.shared.fetchKeystrokes(from: twoDaysAgo, to: now)
        let keepDuration: TimeInterval = 12 * 3600
        self.rawKeystrokes = pastData.filter { now.timeIntervalSince($0) <= keepDuration + 60 }
    }
    
    func addKeystroke(_ date: Date, key: String? = nil) {
        StorageManager.shared.saveKeystroke(date, keyIdentifier: key)
        dataQueue.async {
            self.rawKeystrokes.append(date)
        }
    }
    
    func reloadDataFromStorage() {
        let now = Date()
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now)!
        let pastData = StorageManager.shared.fetchKeystrokes(from: twoDaysAgo, to: now)
        let keepDuration: TimeInterval = 12 * 3600
        
        dataQueue.async {
            self.rawKeystrokes = pastData.filter { now.timeIntervalSince($0) <= keepDuration + 60 }
            self.lastWidgetSyncDate = Date.distantPast
            self.tick()
        }
    }
    
    func startUpdating() {
        timerCancellable?.cancel()
        self.tick()
        // High-frequency heartbeat keeps header metrics and active bucket responsive.
        timerCancellable = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.tick()
            }
    }

    func focusOnBucketEnding(at bucketEnd: Date) {
        if Thread.isMainThread {
            focusedBucketEnd = bucketEnd
            tick()
            return
        }

        DispatchQueue.main.async {
            self.focusedBucketEnd = bucketEnd
            self.tick()
        }
    }

    func returnToRealtime() {
        if Thread.isMainThread {
            focusedBucketEnd = nil
            tick()
            return
        }

        DispatchQueue.main.async {
            self.focusedBucketEnd = nil
            self.tick()
        }
    }
    
    private func tick() {
        let now = Date()
        let interval = selectedWindow.timeInterval
        let capturedFocusedBucketEnd = focusedBucketEnd
        
        dataQueue.async {
            // Keep enough history for both dashboard rendering and widget recomputation.
            let mainChartKeepDuration = interval * Double(self.displayBarCount)
            let widgetKeepDuration: TimeInterval = 12 * 3600
            let keepDuration = max(mainChartKeepDuration, widgetKeepDuration)
            self.rawKeystrokes.removeAll(where: { now.timeIntervalSince($0) > keepDuration + 60 })
            
            // Realtime speed for compact status display.
            let recentLimit = now.addingTimeInterval(-3.0)
            let recentCount = self.rawKeystrokes.filter { $0 >= recentLimit }.count
            let kpm = Double(recentCount) * (60.0 / 3.0)
            
            // Compute aligned bucket boundaries for chart points.
            let snappedNowInt = floor(now.timeIntervalSince1970 / interval) * interval
            let snappedNow = Date(timeIntervalSince1970: snappedNowInt)
            let currentBucketEnd = snappedNow.addingTimeInterval(interval)
            
            var points = [ChartDataPoint]()
            points.reserveCapacity(self.displayBarCount)
            
            for i in 0..<self.displayBarCount {
                let bucketEnd = currentBucketEnd.addingTimeInterval(-Double(i) * interval)
                let bucketStart = bucketEnd.addingTimeInterval(-interval)
                
                let hits = self.rawKeystrokes.filter { $0 >= bucketStart && $0 < bucketEnd }.count
                points.append(ChartDataPoint(time: bucketEnd, value: Double(hits)))
            }
            
            let finalPoints = points.sorted(by: { $0.time < $1.time })
            let latestBucketEnd = finalPoints.last?.time ?? currentBucketEnd

            var effectiveBucketEnd = latestBucketEnd
            var resolvedFocusedBucketEnd: Date? = nil
            if let focused = capturedFocusedBucketEnd,
               finalPoints.contains(where: { abs($0.time.timeIntervalSince(focused)) < 0.0001 }) {
                effectiveBucketEnd = focused
                resolvedFocusedBucketEnd = focused
            }

            let selectedBucketHits = finalPoints.first(where: {
                abs($0.time.timeIntervalSince(effectiveBucketEnd)) < 0.0001
            })?.value ?? (finalPoints.last?.value ?? 0)
            let formattedHits = String(format: "%.0f", selectedBucketHits)

            let topIntervalStart = effectiveBucketEnd.addingTimeInterval(-interval)
            let keyCounts = StorageManager.shared.fetchKeyCounts(from: topIntervalStart, to: effectiveBucketEnd)
            let totalKeyCount = max(1, keyCounts.values.reduce(0, +))
            let topKeys = keyCounts
                .sorted {
                    if $0.value == $1.value {
                        return $0.key < $1.key
                    }
                    return $0.value > $1.value
                }
                .prefix(3)
                .map {
                    TopKeyUsage(
                        key: $0.key,
                        count: $0.value,
                        ratio: Double($0.value) / Double(totalKeyCount)
                    )
                }

            let effectiveKpm: Double
            if resolvedFocusedBucketEnd == nil {
                effectiveKpm = kpm
            } else {
                effectiveKpm = selectedBucketHits / interval * 60.0
            }
            let formattedLiveSpeed = String(format: "%.0f KPM", effectiveKpm)
            
            // Persist pre-aggregated data for WidgetKit consumption.
            self.syncDataToWidget()
            
            DispatchQueue.main.async {
                self.liveSpeedStr = formattedLiveSpeed
                
                if self.currentSpeedStr != formattedHits {
                    withAnimation(.snappy) {
                        self.currentSpeedStr = formattedHits
                    }
                }

                self.topKeyUsages = topKeys
                self.focusedBucketEnd = resolvedFocusedBucketEnd
                
                let newWindowEnd = currentBucketEnd
                let newWindowStart = currentBucketEnd.addingTimeInterval(-interval * Double(self.displayBarCount))
                
                if self.windowEnd != newWindowEnd {
                    // Shift the visible window only when a new bucket starts.
                    withAnimation(.easeInOut(duration: 0.8)) {
                        self.windowEnd = newWindowEnd
                        self.windowStart = newWindowStart
                        self.chartData = finalPoints
                    }
                } else if self.chartData != finalPoints {
                    // During the active bucket, only animate value growth.
                    withAnimation(.easeInOut(duration: 0.2)) {
                        self.chartData = finalPoints
                    }
                }
            }
        }
    }
    
    private var lastWidgetSyncDate = Date.distantPast
    
    private func syncDataToWidget() {
        // Throttle writes and timeline reloads to stay within WidgetKit limits.
        let now = Date()
        guard now.timeIntervalSince(lastWidgetSyncDate) > 300 else { return }
        self.lastWidgetSyncDate = now
        
        let widgetInterval = self.widgetTimeWindow.stepInterval
        let widgetTotalWindow = self.widgetTimeWindow.totalTimeInterval
        let displayCount = 12
        
        let snappedNowInt = floor(now.timeIntervalSince1970 / widgetInterval) * widgetInterval
        // Use only fully closed buckets to avoid partial-bar artifacts.
        let currentBucketEnd = Date(timeIntervalSince1970: snappedNowInt)
        let currentBucketStart = currentBucketEnd.addingTimeInterval(-widgetTotalWindow)
        
        // Rebuild widget points from persisted logs for process-safe consistency.
        let sourceKeystrokes = StorageManager.shared.fetchKeystrokes(from: currentBucketStart, to: currentBucketEnd)
        
        var widgetPoints = [[String: Any]]()
        widgetPoints.reserveCapacity(displayCount)
        
        // Build fixed-size bins for widget rendering.
        for i in 0..<displayCount {
            let bucketEnd = currentBucketEnd.addingTimeInterval(-Double(i) * widgetInterval)
            let bucketStart = bucketEnd.addingTimeInterval(-widgetInterval)
            
            let hits = sourceKeystrokes.filter { $0 >= bucketStart && $0 < bucketEnd }.count
            widgetPoints.append(["time": bucketEnd.timeIntervalSince1970, "value": Double(hits)])
        }
        
        // Timeline payload is stored in chronological order.
        widgetPoints.reverse()
        
        let writeDict: [String: Any] = [
            SharedConstants.historyDataKey: widgetPoints,
            SharedConstants.widgetTimeWindowKey: self.widgetTimeWindow.rawValue
        ]
        
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedConstants.appGroupIdentifier) {
            let fileURL = groupURL.appendingPathComponent("widget_data.json")
            if let data = try? JSONSerialization.data(withJSONObject: writeDict) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
        
        // Notify WidgetKit that shared data has changed.
        WidgetCenter.shared.reloadAllTimelines()
    }
}
