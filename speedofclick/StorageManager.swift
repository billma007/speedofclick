import Foundation
import AppKit
import UniformTypeIdentifiers

/// JSON payload used when exporting all persisted logs.
private struct ExportPayload: Codable {
    let version: String
    let exportedAt: Double
    let files: [String: [Double]]

    init(version: String = "2.0", exportedAt: Double, files: [String: [Double]]) {
        self.version = version
        self.exportedAt = exportedAt
        self.files = files
    }

    enum CodingKeys: String, CodingKey {
        case version
        case exportedAt
        case files
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        exportedAt = try container.decode(Double.self, forKey: .exportedAt)
        files = try container.decode([String: [Double]].self, forKey: .files)

        if let str = try? container.decode(String.self, forKey: .version) {
            version = str
        } else if let intVal = try? container.decode(Int.self, forKey: .version) {
            version = "\(intVal).0"
        } else if let doubleVal = try? container.decode(Double.self, forKey: .version) {
            if doubleVal.rounded() == doubleVal {
                version = "\(Int(doubleVal)).0"
            } else {
                version = String(doubleVal)
            }
        } else {
            version = "1.0"
        }
    }
}

private struct DayLogV2: Codable {
    let version: String
    let dayKey: String
    let bucketSpanSeconds: Int
    let buckets: [String: Int]
}

private enum LogFileFormat {
    case jsonV2
    case jsonNeedsMigration
    case bucketLines
    case legacyEpoch
    case empty
}

private enum DataTransferError: LocalizedError {
    case cancelled

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return L10n.text("common.cancelled")
        }
    }
}

public class StorageManager {
    public static let shared = StorageManager()
    
    private let queue = DispatchQueue(label: "com.speedofclick.storage", qos: .background)
    private var pendingBucketsByDay: [String: [Int: Int]] = [:]
    private var pendingEventCount: Int = 0
    private var lastFlushAt: Date = Date()
    
    private let bucketSpanSeconds: Int = 10
    private let flushInterval: TimeInterval = 10
    private let emergencyFlushThreshold: Int = 2000
    private let dayLogVersion = "2.0"

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }
    
    private var baseDir: URL {
        let defaultURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("speedofclick")
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedConstants.appGroupIdentifier)?.appendingPathComponent("KeystrokesLogs") ?? defaultURL.appendingPathComponent("KeystrokesLogs")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }
    
    private init() {
        migrateLegacyLogsIfNeeded()
    }
    
    public func saveKeystroke(_ date: Date) {
        queue.async {
            self.record(date)

            // Flush periodically and under burst load to bound memory growth.
            let shouldFlushByTime = date.timeIntervalSince(self.lastFlushAt) >= self.flushInterval
            let shouldFlushByCount = self.pendingEventCount >= self.emergencyFlushThreshold
            if shouldFlushByTime || shouldFlushByCount {
                self.flushBuffer()
            }
        }
    }
    
    public func flush() {
        queue.sync { self.flushBuffer() }
    }
    
    private func flushBuffer() {
        guard pendingEventCount > 0 else { return }

        let snapshot = pendingBucketsByDay
        pendingBucketsByDay.removeAll()
        pendingEventCount = 0
        lastFlushAt = Date()

        for (dayKey, counts) in snapshot {
            mergeBucketCounts(counts, intoDayKey: dayKey)
        }
    }
    
    public func fetchKeystrokes(from startDate: Date, to endDate: Date) -> [Date] {
        guard startDate <= endDate else { return [] }

        // Materialize pending in-memory buckets before reading from disk.
        queue.sync { self.flushBuffer() }

        var results: [Date] = []
        let dayKeys = utcDayKeysCoveringRange(from: startDate, to: endDate)
        for dayKey in dayKeys {
            let fileURL = logFileURL(forDayKey: dayKey)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let dates = readDatesFromLogFile(fileURL, expectedDayKey: dayKey)
            results.append(contentsOf: dates)
        }

        return results.filter { $0 >= startDate && $0 <= endDate }
    }

    public func clearAllData(completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            do {
                self.pendingBucketsByDay.removeAll()
                self.pendingEventCount = 0

                if FileManager.default.fileExists(atPath: self.baseDir.path) {
                    let files = try FileManager.default.contentsOfDirectory(at: self.baseDir, includingPropertiesForKeys: nil)
                    for file in files where file.pathExtension == "log" {
                        try FileManager.default.removeItem(at: file)
                    }
                }

                DispatchQueue.main.async {
                    completion(.success(()))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    public func exportData(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            self.flushBuffer()

            do {
                let files = try FileManager.default.contentsOfDirectory(at: self.baseDir, includingPropertiesForKeys: nil)
                    .filter { $0.pathExtension == "log" }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }

                var payloadFiles: [String: [Double]] = [:]
                for file in files {
                    let values = self.readDatesFromLogFile(file).map { $0.timeIntervalSince1970 }
                    payloadFiles[file.lastPathComponent] = values
                }

                let payload = ExportPayload(exportedAt: Date().timeIntervalSince1970, files: payloadFiles)
                let jsonData = try JSONEncoder().encode(payload)

                DispatchQueue.main.async {
                    let panel = NSSavePanel()
                    panel.title = L10n.text("widget.settings.export_data")
                    panel.nameFieldStringValue = "speedofclick-export.json"
                    panel.allowedContentTypes = [.json]

                    if panel.runModal() == .OK, let url = panel.url {
                        do {
                            try jsonData.write(to: url, options: .atomic)
                            completion(.success(url))
                        } catch {
                            completion(.failure(error))
                        }
                    } else {
                        completion(.failure(DataTransferError.cancelled))
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    public func importData(completion: @escaping (Result<Int, Error>) -> Void) {
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.title = L10n.text("widget.settings.import_data")
            panel.allowedContentTypes = [.json]
            panel.canChooseDirectories = false
            panel.canChooseFiles = true

            guard panel.runModal() == .OK, let url = panel.url else {
                completion(.failure(DataTransferError.cancelled))
                return
            }

            do {
                let data = try Data(contentsOf: url)
                let payload = try JSONDecoder().decode(ExportPayload.self, from: data)

                self.queue.async {
                    do {
                        self.pendingBucketsByDay.removeAll()
                        self.pendingEventCount = 0

                        if FileManager.default.fileExists(atPath: self.baseDir.path) {
                            let oldFiles = try FileManager.default.contentsOfDirectory(at: self.baseDir, includingPropertiesForKeys: nil)
                            for file in oldFiles where file.pathExtension == "log" {
                                try FileManager.default.removeItem(at: file)
                            }
                        }

                        var importedBuckets: [String: [Int: Int]] = [:]
                        for (_, values) in payload.files {
                            for ts in values {
                                self.addDateToBuckets(Date(timeIntervalSince1970: ts), to: &importedBuckets)
                            }
                        }

                        for (dayKey, counts) in importedBuckets {
                            self.writeBucketCounts(counts, to: self.logFileURL(forDayKey: dayKey))
                        }

                        DispatchQueue.main.async {
                            completion(.success(importedBuckets.count))
                        }
                    } catch {
                        DispatchQueue.main.async {
                            completion(.failure(error))
                        }
                    }
                }
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    /// Generates synthetic logs for local debugging and visual testing.
    public func injectMockData(completion: @escaping () -> Void) {
        queue.async {
            let calendar = Calendar.current
            let now = Date()
            
            // Build representative data for the recent week.
            for dayOffset in (0...7) {
                guard let targetDay = calendar.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
                
                var dayBuckets: [Int: Int] = [:]
                let dailyHits = Int.random(in: 2000...15000)
                
                for _ in 0..<dailyHits {
                    // Concentrate synthetic activity in daytime hours.
                    let hour = Int.random(in: 9...23)
                    let minute = Int.random(in: 0...59)
                    let second = Int.random(in: 0...59)
                    
                    if let exactTime = calendar.date(bySettingHour: hour, minute: minute, second: second, of: targetDay) {
                        let bucket = self.bucketOffsetUTC(for: exactTime)
                        dayBuckets[bucket, default: 0] += 1
                    }
                }

                let dayKey = self.utcDayKey(for: targetDay)
                self.writeBucketCounts(dayBuckets, to: self.logFileURL(forDayKey: dayKey))
            }
            
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    // MARK: - Internal Log Format Helpers

    private func record(_ date: Date) {
        let dayKey = utcDayKey(for: date)
        let bucket = bucketOffsetUTC(for: date)

        var dayBuckets = pendingBucketsByDay[dayKey] ?? [:]
        dayBuckets[bucket, default: 0] += 1
        pendingBucketsByDay[dayKey] = dayBuckets
        pendingEventCount += 1
    }

    private func utcDayKey(for date: Date) -> String {
        let components = utcCalendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private func utcDayStart(for dayKey: String) -> Date? {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2])
        else {
            return nil
        }

        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return comps.date
    }

    private func bucketOffsetUTC(for date: Date) -> Int {
        let dayStart = utcCalendar.startOfDay(for: date)
        let seconds = Int(date.timeIntervalSince(dayStart))
        let clamped = max(0, min(seconds, 86399))
        return (clamped / bucketSpanSeconds) * bucketSpanSeconds
    }

    private func utcDayKeysCoveringRange(from startDate: Date, to endDate: Date) -> [String] {
        var keys: [String] = []
        var current = utcCalendar.startOfDay(for: startDate)
        let endDay = utcCalendar.startOfDay(for: endDate)

        while current <= endDay {
            keys.append(utcDayKey(for: current))
            guard let next = utcCalendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return keys
    }

    private func logFileURL(forDayKey dayKey: String) -> URL {
        baseDir.appendingPathComponent("\(dayKey).log")
    }

    private func parseBucketLine(_ rawLine: String) -> (offset: Int, count: Int)? {
        let parts = rawLine.split(separator: ",", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let offset = Int(parts[0]),
              let count = Int(parts[1]),
              offset >= 0,
              count > 0
        else {
            return nil
        }
        return (offset, count)
    }

    private func parseDayLogObject(from content: String) -> [String: Any]? {
        guard let data = content.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        return obj
    }

    private func normalizeVersion(_ rawVersion: Any?) -> String? {
        if let str = rawVersion as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let num = rawVersion as? NSNumber {
            let value = num.doubleValue
            if value.rounded() == value {
                return "\(Int(value)).0"
            }
            return String(value)
        }
        return nil
    }

    private func parseBucketDictionary(_ dict: [String: Any]) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for (rawOffset, rawCount) in dict {
            guard let offset = Int(rawOffset), offset >= 0 else { continue }

            let count: Int?
            if let intVal = rawCount as? Int {
                count = intVal
            } else if let numberVal = rawCount as? NSNumber {
                count = numberVal.intValue
            } else if let strVal = rawCount as? String, let intVal = Int(strVal) {
                count = intVal
            } else {
                count = nil
            }

            guard let validCount = count, validCount > 0 else { continue }
            counts[offset, default: 0] += validCount
        }
        return counts
    }

    private func detectFormat(for content: String) -> LogFileFormat {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        if let dayLog = parseDayLogObject(from: trimmed) {
            let version = normalizeVersion(dayLog["version"])
            if version == dayLogVersion, dayLog["buckets"] is [String: Any] {
                return .jsonV2
            }
            return .jsonNeedsMigration
        }

        let lines = trimmed.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard let first = lines.first else { return .empty }
        if parseBucketLine(first) != nil { return .bucketLines }
        if Double(first) != nil { return .legacyEpoch }
        return .legacyEpoch
    }

    private func readBucketCounts(from fileURL: URL) -> [Int: Int] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [:] }

        if let dayLog = parseDayLogObject(from: text),
           let bucketsObject = dayLog["buckets"] as? [String: Any] {
            return parseBucketDictionary(bucketsObject)
        }

        let expectedDayKey = fileURL.deletingPathExtension().lastPathComponent
        var counts: [Int: Int] = [:]
        for rawLine in text.components(separatedBy: .newlines) where !rawLine.isEmpty {
            if let parsed = parseBucketLine(rawLine) {
                counts[parsed.offset, default: 0] += parsed.count
            } else if let ts = Double(rawLine) {
                let date = Date(timeIntervalSince1970: ts)
                let dayKey = utcDayKey(for: date)
                guard dayKey == expectedDayKey else { continue }
                let offset = bucketOffsetUTC(for: date)
                counts[offset, default: 0] += 1
            }
        }
        return counts
    }

    private func writeBucketCounts(_ counts: [Int: Int], to fileURL: URL) {
        if counts.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }

        var normalized: [String: Int] = [:]
        for offset in counts.keys.sorted() {
            guard let count = counts[offset], count > 0 else { continue }
            normalized[String(offset)] = count
        }

        guard !normalized.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }

        let dayKey = fileURL.deletingPathExtension().lastPathComponent
        let payload = DayLogV2(
            version: dayLogVersion,
            dayKey: dayKey,
            bucketSpanSeconds: bucketSpanSeconds,
            buckets: normalized
        )

        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(payload) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func mergeBucketCounts(_ incoming: [Int: Int], intoDayKey dayKey: String) {
        guard !incoming.isEmpty else { return }

        let fileURL = logFileURL(forDayKey: dayKey)
        var merged = readBucketCounts(from: fileURL)
        for (offset, count) in incoming where count > 0 {
            merged[offset, default: 0] += count
        }
        writeBucketCounts(merged, to: fileURL)
    }

    private func readDatesFromLogFile(_ fileURL: URL, expectedDayKey: String? = nil) -> [Date] {
        let dayKey = expectedDayKey ?? fileURL.deletingPathExtension().lastPathComponent
        guard let dayStart = utcDayStart(for: dayKey) else { return [] }

        let bucketCounts = readBucketCounts(from: fileURL)
        guard !bucketCounts.isEmpty else { return [] }

        var dates: [Date] = []
        let totalCount = bucketCounts.values.reduce(0, +)
        dates.reserveCapacity(totalCount)

        for offset in bucketCounts.keys.sorted() {
            guard let count = bucketCounts[offset], count > 0 else { continue }
            let time = dayStart.addingTimeInterval(TimeInterval(offset))
            for _ in 0..<count {
                dates.append(time)
            }
        }

        return dates
    }

    private func addDateToBuckets(_ date: Date, to bucketsByDay: inout [String: [Int: Int]]) {
        let dayKey = utcDayKey(for: date)
        let offset = bucketOffsetUTC(for: date)

        var counts = bucketsByDay[dayKey] ?? [:]
        counts[offset, default: 0] += 1
        bucketsByDay[dayKey] = counts
    }

    private func migrateLegacyLogsIfNeeded() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil) else { return }

        let logFiles = files.filter { $0.pathExtension == "log" }
        guard !logFiles.isEmpty else { return }

        var migratedBuckets: [String: [Int: Int]] = [:]
        var filesToDelete: [URL] = []

        for file in logFiles {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            switch detectFormat(for: text) {
            case .jsonV2:
                continue
            case .jsonNeedsMigration, .bucketLines:
                let fileDayKey = file.deletingPathExtension().lastPathComponent
                let migratedCounts = readBucketCounts(from: file)

                if migratedCounts.isEmpty {
                    filesToDelete.append(file)
                    continue
                }

                let targetDayKey: String
                if let dayLog = parseDayLogObject(from: text),
                   let rawDayKey = dayLog["dayKey"] as? String,
                   utcDayStart(for: rawDayKey) != nil {
                    targetDayKey = rawDayKey
                } else {
                    targetDayKey = fileDayKey
                }

                var current = migratedBuckets[targetDayKey] ?? [:]
                for (offset, count) in migratedCounts where count > 0 {
                    current[offset, default: 0] += count
                }
                migratedBuckets[targetDayKey] = current
                filesToDelete.append(file)
            case .empty:
                filesToDelete.append(file)
            case .legacyEpoch:
                filesToDelete.append(file)
                for rawLine in text.components(separatedBy: .newlines) where !rawLine.isEmpty {
                    guard let ts = Double(rawLine) else { continue }
                    addDateToBuckets(Date(timeIntervalSince1970: ts), to: &migratedBuckets)
                }
            }
        }

        guard !filesToDelete.isEmpty else { return }

        for file in filesToDelete {
            try? fm.removeItem(at: file)
        }

        for (dayKey, counts) in migratedBuckets {
            mergeBucketCounts(counts, intoDayKey: dayKey)
        }
    }
}

