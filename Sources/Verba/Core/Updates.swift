import Foundation

/// Asks GitHub whether a newer release exists. The only network request Verba makes; it can be turned off in Settings.
enum Updates {
    struct Release: Equatable {
        var version: String
        var page: URL
    }

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// nil when up to date.
    /// Follows the "latest release" page to its tag: unlike the API, it has no tight anonymous rate limit.
    static func newerRelease() async throws -> Release? {
        var request = URLRequest(url: URL(string: "https://github.com/miguelms95/verba--app/releases/latest")!)
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let page = response.url,
              page.deletingLastPathComponent().lastPathComponent == "tag" else {
            throw TranscriberError(errorDescription: tr("GitHub did not answer"))
        }
        let version = String(page.lastPathComponent.drop { $0 == "v" })
        return isNewer(version, than: currentVersion) ? Release(version: version, page: page) : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }
}
