import Foundation
import AppKit

/// Result of checking the latest GitHub release against the running app version.
enum UpdateCheckResult {
    case upToDate
    case updateAvailable(latestVersion: String, releaseURL: URL)
    case failed(message: String)
}

private struct GitHubReleasePayload: Decodable {
    let tagName: String
    let name: String
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
    }
}

/// Lightweight update checker based on the public GitHub Releases API.
final class UpdateChecker {
    static let shared = UpdateChecker()

    private let latestReleaseAPI = URL(string: "https://api.github.com/repos/billma007/speedofclick/releases/latest")!
    private let fallbackReleasePage = URL(string: "https://github.com/billma007/speedofclick/releases")!

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    private init() {}

    func checkForUpdates(completion: @escaping (UpdateCheckResult) -> Void) {
        let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"

        var request = URLRequest(url: latestReleaseAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("speedofclick/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: request) { data, response, error in
            let finish: (UpdateCheckResult) -> Void = { result in
                DispatchQueue.main.async {
                    completion(result)
                }
            }

            if let error {
                finish(.failed(message: error.localizedDescription))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                finish(.failed(message: "Invalid server response"))
                return
            }

            guard (200..<300).contains(httpResponse.statusCode), let data else {
                finish(.failed(message: "HTTP \(httpResponse.statusCode)"))
                return
            }

            do {
                let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
                let candidate = payload.tagName.isEmpty ? payload.name : payload.tagName
                let latestVersion = Self.normalizeVersion(candidate)
                guard !latestVersion.isEmpty else {
                    finish(.failed(message: "Invalid release version"))
                    return
                }

                if Self.isVersion(latestVersion, greaterThan: currentVersion) {
                    let url = URL(string: payload.htmlURL) ?? self.fallbackReleasePage
                    finish(.updateAvailable(latestVersion: latestVersion, releaseURL: url))
                } else {
                    finish(.upToDate)
                }
            } catch {
                finish(.failed(message: error.localizedDescription))
            }
        }.resume()
    }

    func openReleasePage(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private static func normalizeVersion(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let droppedV = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        let allowed = CharacterSet(charactersIn: "0123456789.")
        let cleaned = droppedV.unicodeScalars
            .prefix { allowed.contains($0) }
            .map { Character($0) }
        return String(cleaned)
    }

    private static func isVersion(_ lhs: String, greaterThan rhs: String) -> Bool {
        let left = versionComponents(lhs)
        let right = versionComponents(rhs)
        let maxCount = max(left.count, right.count)

        for idx in 0..<maxCount {
            let l = idx < left.count ? left[idx] : 0
            let r = idx < right.count ? right[idx] : 0
            if l != r {
                return l > r
            }
        }
        return false
    }

    private static func versionComponents(_ version: String) -> [Int] {
        normalizeVersion(version)
            .split(separator: ".")
            .compactMap { Int($0) }
    }
}
