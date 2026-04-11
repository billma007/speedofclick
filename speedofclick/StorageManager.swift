import Foundation
import AppKit
import UniformTypeIdentifiers

/// JSON payload used when exporting all persisted logs.
private struct ExportPayload: Codable {
    let version: String
    let exportedAt: Double
    let files: [String: [Double]]

    init(version: String = "3.0", exportedAt: Double, files: [String: [Double]]) {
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

private struct DayLogV3: Codable {
    let version: String
    let dayKey: String
    let minuteSpanSeconds: Int
    let minuteBuckets: [String: Int]
    let minuteKeyBuckets: [String: [String: Int]]
    let keyTotals: [String: Int]
}

private struct DayLogSnapshot {
    var minuteBuckets: [Int: Int]
    var minuteKeyBuckets: [Int: [String: Int]]
    var keyTotals: [String: Int]

    static let empty = DayLogSnapshot(minuteBuckets: [:], minuteKeyBuckets: [:], keyTotals: [:])
}

private enum LogFileFormat {
    case jsonV3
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
    private var pendingMinuteBucketsByDay: [String: [Int: Int]] = [:]
    private var pendingMinuteKeyBucketsByDay: [String: [Int: [String: Int]]] = [:]
    private var pendingKeyTotalsByDay: [String: [String: Int]] = [:]
    private var pendingEventCount: Int = 0
    private var lastFlushAt: Date = Date()
    
    private let minuteSpanSeconds: Int = 60
    private let legacyV2BucketSpanSeconds: Int = 10
    private let flushInterval: TimeInterval = 10
    private let emergencyFlushThreshold: Int = 2000
    private let dayLogVersion = "3.0"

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
    
    public func saveKeystroke(_ date: Date, keyIdentifier: String? = nil) {
        queue.async {
            self.record(date, keyIdentifier: keyIdentifier)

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

        let minuteSnapshot = pendingMinuteBucketsByDay
        let minuteKeySnapshot = pendingMinuteKeyBucketsByDay
        let keySnapshot = pendingKeyTotalsByDay
        pendingMinuteBucketsByDay.removeAll()
        pendingMinuteKeyBucketsByDay.removeAll()
        pendingKeyTotalsByDay.removeAll()
        pendingEventCount = 0
        lastFlushAt = Date()

        for dayKey in Set(minuteSnapshot.keys).union(keySnapshot.keys).union(minuteKeySnapshot.keys) {
            let minuteBuckets = minuteSnapshot[dayKey] ?? [:]
            let minuteKeyBuckets = minuteKeySnapshot[dayKey] ?? [:]
            let keyTotals = keySnapshot[dayKey] ?? [:]
            mergeDayLogSnapshot(
                DayLogSnapshot(
                    minuteBuckets: minuteBuckets,
                    minuteKeyBuckets: minuteKeyBuckets,
                    keyTotals: keyTotals
                ),
                intoDayKey: dayKey
            )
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

    public func fetchKeyCounts(from startDate: Date, to endDate: Date) -> [String: Int] {
        guard startDate <= endDate else { return [:] }

        // Materialize pending in-memory buckets before reading from disk.
        queue.sync { self.flushBuffer() }

        var totals: [String: Int] = [:]
        let dayKeys = utcDayKeysCoveringRange(from: startDate, to: endDate)
        for dayKey in dayKeys {
            let fileURL = logFileURL(forDayKey: dayKey)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }

            let partial = readKeyCountsFromLogFile(
                fileURL,
                expectedDayKey: dayKey,
                from: startDate,
                to: endDate
            )
            for (key, count) in partial where count > 0 {
                totals[key, default: 0] += count
            }
        }

        return totals
    }

    public func clearAllData(completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            do {
                self.pendingMinuteBucketsByDay.removeAll()
                self.pendingMinuteKeyBucketsByDay.removeAll()
                self.pendingKeyTotalsByDay.removeAll()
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
                        self.pendingMinuteBucketsByDay.removeAll()
                        self.pendingMinuteKeyBucketsByDay.removeAll()
                        self.pendingKeyTotalsByDay.removeAll()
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
                                self.addDateToBuckets(
                                    Date(timeIntervalSince1970: ts),
                                    bucketSpanSeconds: self.minuteSpanSeconds,
                                    to: &importedBuckets
                                )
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
                        let bucket = self.bucketOffsetUTC(for: exactTime, bucketSpanSeconds: self.minuteSpanSeconds)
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

    private func record(_ date: Date, keyIdentifier: String?) {
        let dayKey = utcDayKey(for: date)
        let minuteOffset = bucketOffsetUTC(for: date, bucketSpanSeconds: minuteSpanSeconds)

        var minuteBuckets = pendingMinuteBucketsByDay[dayKey] ?? [:]
        minuteBuckets[minuteOffset, default: 0] += 1
        pendingMinuteBucketsByDay[dayKey] = minuteBuckets

        let key = normalizeKeyIdentifier(keyIdentifier)

        var minuteKeyBuckets = pendingMinuteKeyBucketsByDay[dayKey] ?? [:]
        var minuteKeys = minuteKeyBuckets[minuteOffset] ?? [:]
        minuteKeys[key, default: 0] += 1
        minuteKeyBuckets[minuteOffset] = minuteKeys
        pendingMinuteKeyBucketsByDay[dayKey] = minuteKeyBuckets

        var keyTotals = pendingKeyTotalsByDay[dayKey] ?? [:]
        keyTotals[key, default: 0] += 1
        pendingKeyTotalsByDay[dayKey] = keyTotals

        pendingEventCount += 1
    }

    private func normalizeKeyIdentifier(_ raw: String?) -> String {
        guard let raw,
              !raw.isEmpty
        else {
            return "others"
        }

        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard !normalized.isEmpty,
              normalized.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else {
            return "others"
        }

        return String(normalized.prefix(32))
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

    private func bucketOffsetUTC(for date: Date, bucketSpanSeconds: Int) -> Int {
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

    private func parseCountDictionary(_ dict: [String: Any]) -> [Int: Int] {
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

    private func parseKeyTotalsDictionary(_ dict: [String: Any]) -> [String: Int] {
        var totals: [String: Int] = [:]
        for (rawKey, rawCount) in dict {
            let key = normalizeKeyIdentifier(rawKey)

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
            totals[key, default: 0] += validCount
        }
        return totals
    }

    private func parseMinuteKeyBucketsDictionary(_ dict: [String: Any]) -> [Int: [String: Int]] {
        var buckets: [Int: [String: Int]] = [:]
        for (rawOffset, rawValue) in dict {
            guard let offset = Int(rawOffset), offset >= 0 else { continue }
            guard let keyDict = rawValue as? [String: Any] else { continue }
            let parsed = parseKeyTotalsDictionary(keyDict)
            guard !parsed.isEmpty else { continue }
            buckets[offset] = parsed
        }
        return buckets
    }

    private func unknownMinuteKeyBuckets(from minuteBuckets: [Int: Int]) -> [Int: [String: Int]] {
        var result: [Int: [String: Int]] = [:]
        for (offset, count) in minuteBuckets where count > 0 {
            result[offset] = ["others": count]
        }
        return result
    }

    private func unknownOnlyKeyTotals(from minuteBuckets: [Int: Int]) -> [String: Int] {
        let total = minuteBuckets.values.reduce(0, +)
        guard total > 0 else { return [:] }
        return ["others": total]
    }

    private func convertV2BucketsToMinuteBuckets(_ v2Buckets: [Int: Int]) -> [Int: Int] {
        var minuteBuckets: [Int: Int] = [:]
        for (offset, count) in v2Buckets where count > 0 {
            let clamped = max(0, min(offset, 86399))
            let minuteOffset = (clamped / minuteSpanSeconds) * minuteSpanSeconds
            minuteBuckets[minuteOffset, default: 0] += count
        }
        return minuteBuckets
    }

    private func convertLegacyEpochLinesToV2Buckets(_ lines: [String]) -> [String: [Int: Int]] {
        var bucketsByDay: [String: [Int: Int]] = [:]
        for rawLine in lines {
            guard let ts = Double(rawLine) else { continue }
            addDateToBuckets(
                Date(timeIntervalSince1970: ts),
                bucketSpanSeconds: legacyV2BucketSpanSeconds,
                to: &bucketsByDay
            )
        }
        return bucketsByDay
    }

    private func detectFormat(for content: String) -> LogFileFormat {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        if let dayLog = parseDayLogObject(from: trimmed) {
            let version = normalizeVersion(dayLog["version"])
            if version == dayLogVersion, dayLog["minuteBuckets"] is [String: Any] {
                return .jsonV3
            }
            if version == "2.0", dayLog["buckets"] is [String: Any] {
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

    private func readDayLogSnapshot(from fileURL: URL) -> DayLogSnapshot {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return .empty }
        let expectedDayKey = fileURL.deletingPathExtension().lastPathComponent
        let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }

        if let dayLog = parseDayLogObject(from: text) {
            let version = normalizeVersion(dayLog["version"]) ?? "1.0"

            if version == dayLogVersion {
                let minuteBuckets = parseCountDictionary((dayLog["minuteBuckets"] as? [String: Any]) ?? [:])
                var minuteKeyBuckets = parseMinuteKeyBucketsDictionary((dayLog["minuteKeyBuckets"] as? [String: Any]) ?? [:])
                if minuteKeyBuckets.isEmpty {
                    minuteKeyBuckets = unknownMinuteKeyBuckets(from: minuteBuckets)
                }
                var keyTotals = parseKeyTotalsDictionary((dayLog["keyTotals"] as? [String: Any]) ?? [:])
                if keyTotals.isEmpty {
                    keyTotals = unknownOnlyKeyTotals(from: minuteBuckets)
                }
                return DayLogSnapshot(
                    minuteBuckets: minuteBuckets,
                    minuteKeyBuckets: minuteKeyBuckets,
                    keyTotals: keyTotals
                )
            }

            if version == "2.0" {
                let v2Buckets = parseCountDictionary((dayLog["buckets"] as? [String: Any]) ?? [:])
                let minuteBuckets = convertV2BucketsToMinuteBuckets(v2Buckets)
                return DayLogSnapshot(
                    minuteBuckets: minuteBuckets,
                    minuteKeyBuckets: unknownMinuteKeyBuckets(from: minuteBuckets),
                    keyTotals: unknownOnlyKeyTotals(from: minuteBuckets)
                )
            }

            var migratedSource: [Int: Int] = [:]
            if let buckets = dayLog["buckets"] as? [String: Any] {
                migratedSource = parseCountDictionary(buckets)
            }
            if migratedSource.isEmpty, let minuteBuckets = dayLog["minuteBuckets"] as? [String: Any] {
                migratedSource = parseCountDictionary(minuteBuckets)
            }

            guard !migratedSource.isEmpty else {
                return .empty
            }

            let sourceSpan = (dayLog["bucketSpanSeconds"] as? NSNumber)?.intValue
            let treatedAsMinute = sourceSpan == minuteSpanSeconds || dayLog["minuteSpanSeconds"] as? NSNumber != nil
            let minuteBuckets = treatedAsMinute ? migratedSource : convertV2BucketsToMinuteBuckets(migratedSource)
            var minuteKeyBuckets = parseMinuteKeyBucketsDictionary((dayLog["minuteKeyBuckets"] as? [String: Any]) ?? [:])
            if minuteKeyBuckets.isEmpty {
                minuteKeyBuckets = unknownMinuteKeyBuckets(from: minuteBuckets)
            }
            var keyTotals = parseKeyTotalsDictionary((dayLog["keyTotals"] as? [String: Any]) ?? [:])
            if keyTotals.isEmpty {
                keyTotals = unknownOnlyKeyTotals(from: minuteBuckets)
            }
            return DayLogSnapshot(
                minuteBuckets: minuteBuckets,
                minuteKeyBuckets: minuteKeyBuckets,
                keyTotals: keyTotals
            )
        }

        if let first = lines.first, parseBucketLine(first) != nil {
            var v2Buckets: [Int: Int] = [:]
            for rawLine in lines {
                guard let parsed = parseBucketLine(rawLine) else { continue }
                v2Buckets[parsed.offset, default: 0] += parsed.count
            }
            let minuteBuckets = convertV2BucketsToMinuteBuckets(v2Buckets)
            return DayLogSnapshot(
                minuteBuckets: minuteBuckets,
                minuteKeyBuckets: unknownMinuteKeyBuckets(from: minuteBuckets),
                keyTotals: unknownOnlyKeyTotals(from: minuteBuckets)
            )
        }

        // 1.0 path: legacy epoch lines -> 2.0 buckets -> 3.0 snapshot.
        let v2ByDay = convertLegacyEpochLinesToV2Buckets(lines)
        let v2Buckets = v2ByDay[expectedDayKey] ?? [:]
        let minuteBuckets = convertV2BucketsToMinuteBuckets(v2Buckets)
        return DayLogSnapshot(
            minuteBuckets: minuteBuckets,
            minuteKeyBuckets: unknownMinuteKeyBuckets(from: minuteBuckets),
            keyTotals: unknownOnlyKeyTotals(from: minuteBuckets)
        )
    }

    private func writeDayLogSnapshot(_ snapshot: DayLogSnapshot, to fileURL: URL) {
        if snapshot.minuteBuckets.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }

        var normalizedMinuteBuckets: [String: Int] = [:]
        for offset in snapshot.minuteBuckets.keys.sorted() {
            guard let count = snapshot.minuteBuckets[offset], count > 0 else { continue }
            normalizedMinuteBuckets[String(offset)] = count
        }

        guard !normalizedMinuteBuckets.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }

        var normalizedKeyTotals: [String: Int] = [:]
        for (rawKey, rawCount) in snapshot.keyTotals where rawCount > 0 {
            let key = normalizeKeyIdentifier(rawKey)
            normalizedKeyTotals[key, default: 0] += rawCount
        }

        var normalizedMinuteKeyBuckets: [String: [String: Int]] = [:]
        for offset in snapshot.minuteKeyBuckets.keys.sorted() {
            guard let minuteKeyTotals = snapshot.minuteKeyBuckets[offset] else { continue }
            var normalizedPerMinute: [String: Int] = [:]
            for (rawKey, rawCount) in minuteKeyTotals where rawCount > 0 {
                let key = normalizeKeyIdentifier(rawKey)
                normalizedPerMinute[key, default: 0] += rawCount
            }
            if !normalizedPerMinute.isEmpty {
                normalizedMinuteKeyBuckets[String(offset)] = normalizedPerMinute
            }
        }

        if normalizedMinuteKeyBuckets.isEmpty {
            normalizedMinuteKeyBuckets = unknownMinuteKeyBuckets(from: snapshot.minuteBuckets)
                .reduce(into: [String: [String: Int]]()) { partial, item in
                    partial[String(item.key)] = item.value
                }
        }

        if normalizedKeyTotals.isEmpty {
            let total = normalizedMinuteBuckets.values.reduce(0, +)
            if total > 0 {
                normalizedKeyTotals["others"] = total
            }
        }

        let dayKey = fileURL.deletingPathExtension().lastPathComponent
        let payload = DayLogV3(
            version: dayLogVersion,
            dayKey: dayKey,
            minuteSpanSeconds: minuteSpanSeconds,
            minuteBuckets: normalizedMinuteBuckets,
            minuteKeyBuckets: normalizedMinuteKeyBuckets,
            keyTotals: normalizedKeyTotals
        )

        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(payload) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func mergeDayLogSnapshot(_ incoming: DayLogSnapshot, intoDayKey dayKey: String) {
        guard !incoming.minuteBuckets.isEmpty || !incoming.keyTotals.isEmpty else { return }

        let fileURL = logFileURL(forDayKey: dayKey)
        var merged = readDayLogSnapshot(from: fileURL)

        for (offset, count) in incoming.minuteBuckets where count > 0 {
            merged.minuteBuckets[offset, default: 0] += count
        }

        for (offset, keyDict) in incoming.minuteKeyBuckets {
            var minute = merged.minuteKeyBuckets[offset] ?? [:]
            for (key, count) in keyDict where count > 0 {
                let normalized = normalizeKeyIdentifier(key)
                minute[normalized, default: 0] += count
            }
            if !minute.isEmpty {
                merged.minuteKeyBuckets[offset] = minute
            }
        }

        for (key, count) in incoming.keyTotals where count > 0 {
            let normalized = normalizeKeyIdentifier(key)
            merged.keyTotals[normalized, default: 0] += count
        }

        writeDayLogSnapshot(merged, to: fileURL)
    }

    private func readBucketCounts(from fileURL: URL) -> [Int: Int] {
        readDayLogSnapshot(from: fileURL).minuteBuckets
    }

    private func writeBucketCounts(_ counts: [Int: Int], to fileURL: URL) {
        let snapshot = DayLogSnapshot(
            minuteBuckets: counts,
            minuteKeyBuckets: unknownMinuteKeyBuckets(from: counts),
            keyTotals: unknownOnlyKeyTotals(from: counts)
        )
        writeDayLogSnapshot(snapshot, to: fileURL)
    }

    private func mergeBucketCounts(_ incoming: [Int: Int], intoDayKey dayKey: String) {
        let snapshot = DayLogSnapshot(
            minuteBuckets: incoming,
            minuteKeyBuckets: unknownMinuteKeyBuckets(from: incoming),
            keyTotals: unknownOnlyKeyTotals(from: incoming)
        )
        mergeDayLogSnapshot(snapshot, intoDayKey: dayKey)
    }

    private func readDatesFromLogFile(_ fileURL: URL, expectedDayKey: String? = nil) -> [Date] {
        let dayKey = expectedDayKey ?? fileURL.deletingPathExtension().lastPathComponent
        guard let dayStart = utcDayStart(for: dayKey) else { return [] }

        let minuteBuckets = readBucketCounts(from: fileURL)
        guard !minuteBuckets.isEmpty else { return [] }

        var dates: [Date] = []
        let totalCount = minuteBuckets.values.reduce(0, +)
        dates.reserveCapacity(totalCount)

        for offset in minuteBuckets.keys.sorted() {
            guard let count = minuteBuckets[offset], count > 0 else { continue }
            let time = dayStart.addingTimeInterval(TimeInterval(offset))
            for _ in 0..<count {
                dates.append(time)
            }
        }

        return dates
    }

    private func readKeyCountsFromLogFile(
        _ fileURL: URL,
        expectedDayKey: String? = nil,
        from startDate: Date,
        to endDate: Date
    ) -> [String: Int] {
        let dayKey = expectedDayKey ?? fileURL.deletingPathExtension().lastPathComponent
        guard let dayStart = utcDayStart(for: dayKey) else { return [:] }

        let snapshot = readDayLogSnapshot(from: fileURL)
        guard !snapshot.minuteKeyBuckets.isEmpty else { return [:] }

        var totals: [String: Int] = [:]
        for (offset, keyDict) in snapshot.minuteKeyBuckets {
            let bucketStart = dayStart.addingTimeInterval(TimeInterval(offset))
            let bucketEnd = bucketStart.addingTimeInterval(TimeInterval(minuteSpanSeconds))
            guard bucketEnd > startDate, bucketStart <= endDate else { continue }

            for (key, count) in keyDict where count > 0 {
                let normalized = normalizeKeyIdentifier(key)
                totals[normalized, default: 0] += count
            }
        }
        return totals
    }

    private func addDateToBuckets(_ date: Date, bucketSpanSeconds: Int, to bucketsByDay: inout [String: [Int: Int]]) {
        let dayKey = utcDayKey(for: date)
        let offset = bucketOffsetUTC(for: date, bucketSpanSeconds: bucketSpanSeconds)

        var counts = bucketsByDay[dayKey] ?? [:]
        counts[offset, default: 0] += 1
        bucketsByDay[dayKey] = counts
    }

    private func mergeSnapshots(_ lhs: DayLogSnapshot, _ rhs: DayLogSnapshot) -> DayLogSnapshot {
        var minuteBuckets = lhs.minuteBuckets
        for (offset, count) in rhs.minuteBuckets where count > 0 {
            minuteBuckets[offset, default: 0] += count
        }

        var minuteKeyBuckets = lhs.minuteKeyBuckets
        for (offset, keyDict) in rhs.minuteKeyBuckets {
            var current = minuteKeyBuckets[offset] ?? [:]
            for (key, count) in keyDict where count > 0 {
                let normalized = normalizeKeyIdentifier(key)
                current[normalized, default: 0] += count
            }
            if !current.isEmpty {
                minuteKeyBuckets[offset] = current
            }
        }

        var keyTotals = lhs.keyTotals
        for (key, count) in rhs.keyTotals where count > 0 {
            let normalized = normalizeKeyIdentifier(key)
            keyTotals[normalized, default: 0] += count
        }

        return DayLogSnapshot(minuteBuckets: minuteBuckets, minuteKeyBuckets: minuteKeyBuckets, keyTotals: keyTotals)
    }

    private func migrateLegacyLogsIfNeeded() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil) else { return }

        let logFiles = files.filter { $0.pathExtension == "log" }
        guard !logFiles.isEmpty else { return }

        var migratedByDay: [String: DayLogSnapshot] = [:]
        var filesToDelete: [URL] = []

        for file in logFiles {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let format = detectFormat(for: text)

            switch format {
            case .jsonV3:
                continue

            case .jsonV2, .jsonNeedsMigration, .bucketLines:
                let snapshot = readDayLogSnapshot(from: file)
                guard !snapshot.minuteBuckets.isEmpty else {
                    filesToDelete.append(file)
                    continue
                }

                let fallbackDayKey = file.deletingPathExtension().lastPathComponent
                let targetDayKey: String
                if let dayLog = parseDayLogObject(from: text),
                   let rawDayKey = dayLog["dayKey"] as? String,
                   utcDayStart(for: rawDayKey) != nil {
                    targetDayKey = rawDayKey
                } else {
                    targetDayKey = fallbackDayKey
                }

                let existing = migratedByDay[targetDayKey] ?? .empty
                migratedByDay[targetDayKey] = mergeSnapshots(existing, snapshot)
                filesToDelete.append(file)

            case .legacyEpoch:
                filesToDelete.append(file)
                let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }

                // Required migration path: 1.0 -> 2.0 -> 3.0.
                let v2BucketsByDay = convertLegacyEpochLinesToV2Buckets(lines)
                for (dayKey, v2Buckets) in v2BucketsByDay {
                    let minuteBuckets = convertV2BucketsToMinuteBuckets(v2Buckets)
                    let v3Snapshot = DayLogSnapshot(
                        minuteBuckets: minuteBuckets,
                        minuteKeyBuckets: unknownMinuteKeyBuckets(from: minuteBuckets),
                        keyTotals: unknownOnlyKeyTotals(from: minuteBuckets)
                    )

                    let existing = migratedByDay[dayKey] ?? .empty
                    migratedByDay[dayKey] = mergeSnapshots(existing, v3Snapshot)
                }

            case .empty:
                filesToDelete.append(file)
            }
        }

        guard !filesToDelete.isEmpty || !migratedByDay.isEmpty else { return }

        for file in filesToDelete {
            try? fm.removeItem(at: file)
        }

        for (dayKey, snapshot) in migratedByDay {
            mergeDayLogSnapshot(snapshot, intoDayKey: dayKey)
        }
    }
}

