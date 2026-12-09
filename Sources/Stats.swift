import Foundation

/// Which site to count, saved in the app's preferences.
struct Site: Equatable {
    var host: String
    var account: String
    var since: Date

    private static let d = UserDefaults.standard

    static func load() -> Site? {
        guard let host = d.string(forKey: "host"), let account = d.string(forKey: "account"),
              d.object(forKey: "since") != nil else { return nil }
        return Site(host: host, account: account, since: Date(timeIntervalSince1970: d.double(forKey: "since")))
    }

    func save() {
        Site.d.set(host, forKey: "host")
        Site.d.set(account, forKey: "account")
        Site.d.set(since.timeIntervalSince1970, forKey: "since")
    }

    static func clear() { ["host", "account", "since"].forEach(d.removeObject) }

    var dashboard: URL { URL(string: "https://dash.cloudflare.com/\(account)/web-analytics")! }
    // ".human" marks totals counted without bots; older caches included them.
    var cacheKey: String { "weeklyTotals.\(host).\(Int(since.timeIntervalSince1970)).human" }
}

/// Reads page views for the site from Cloudflare Web Analytics (GraphQL API).
@MainActor
final class Stats: ObservableObject {
    @Published var site = Site.load()
    @Published var views: Int?
    @Published var visits: Int?
    @Published var updated: Date?
    @Published var error: String?
    @Published var hasToken = Token.read() != nil
    @Published var loading = false

    var ready: Bool { site != nil && hasToken }

    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        hasToken = Token.read() != nil
        guard let site, let token = Token.read() else { return }
        loading = true
        Task {
            do {
                let cached = UserDefaults.standard.dictionary(forKey: site.cacheKey) as? [String: [Int]] ?? [:]
                let (v, s, cache) = try await Self.total(site: site, token: token, cache: cached)
                UserDefaults.standard.set(cache, forKey: site.cacheKey)
                views = v; visits = s; updated = Date(); error = nil
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }

    func reset() {
        Token.delete(); Site.clear()
        site = nil; hasToken = false
        views = nil; visits = nil; updated = nil; error = nil
    }

    // MARK: totals

    nonisolated private static let week: TimeInterval = 7 * 86400

    /// Sums views and visits week by week since `site.since`. A week is cached once it has been
    /// closed for a day, so the total survives Cloudflare dropping data older than six months.
    nonisolated static func total(site: Site, token: String, cache: [String: [Int]]) async throws -> (Int, Int, [String: [Int]]) {
        var cache = cache
        var views = 0, visits = 0
        var from = site.since
        let now = Date()
        while from < now {
            let to = min(from + week, now)
            let key = String(Int(from.timeIntervalSince1970))
            let closed = from + week < now - 86400
            if closed, let c = cache[key], c.count == 2 {
                views += c[0]; visits += c[1]
            } else {
                let (v, s) = try await query(site: site, token: token, from: from, to: to)
                views += v; visits += s
                if closed { cache[key] = [v, s] }
            }
            from += week
        }
        return (views, visits, cache)
    }

    nonisolated static func query(site: Site, token: String, from: Date, to: Date) async throws -> (Int, Int) {
        let iso = ISO8601DateFormatter()
        let gql = """
        query($acc: String!, $from: Time!, $to: Time!, $host: String!) {
          viewer { accounts(filter: { accountTag: $acc }) {
            rumPageloadEventsAdaptiveGroups(limit: 1, filter: { datetime_geq: $from, datetime_lt: $to, requestHost: $host,
              userAgentBrowser_notin: ["Unknown", "ChromeHeadless", "HeadlessChrome"] }) {
              count
              sum { visits }
            }
          } }
        }
        """
        let body: [String: Any] = [
            "query": gql,
            "variables": ["acc": site.account, "from": iso.string(from: from), "to": iso.string(from: to), "host": site.host],
        ]
        var req = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/graphql")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20

        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let errs = json?["errors"] as? [[String: Any]], let msg = errs.first?["message"] as? String {
            throw StatsError(msg)
        }
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw StatsError("Cloudflare returned HTTP \(http.statusCode)")
        }
        guard let viewer = (json?["data"] as? [String: Any])?["viewer"] as? [String: Any],
              let accounts = viewer["accounts"] as? [[String: Any]]
        else { throw StatsError("Unexpected response from Cloudflare") }
        guard let acc = accounts.first else { throw StatsError("No Cloudflare account with that ID for this token") }
        let rows = acc["rumPageloadEventsAdaptiveGroups"] as? [[String: Any]] ?? []
        guard let row = rows.first else { return (0, 0) }
        let views = row["count"] as? Int ?? 0
        let visits = (row["sum"] as? [String: Any])?["visits"] as? Int ?? 0
        return (views, visits)
    }
}

struct StatsError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// The Cloudflare API token, kept in a file only this user can read.
enum Token {
    static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SiteViews")
    static let file = dir.appendingPathComponent("cloudflare-token")

    static func read() -> String? {
        guard let s = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func save(_ token: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        fm.createFile(atPath: file.path, contents: Data(token.utf8), attributes: [.posixPermissions: 0o600])
    }

    static func delete() { try? FileManager.default.removeItem(at: file) }

    /// Returns nil if the token can read this site's analytics, otherwise what's wrong.
    static func verify(_ token: String, site: Site) async -> String? {
        do {
            _ = try await Stats.query(site: site, token: token, from: Date() - 3600, to: Date())
            return nil
        } catch {
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("authentication") || msg.contains("401") || msg.contains("403") {
                return "Cloudflare rejected that token. Check it has Account Analytics: Read for this account."
            }
            return msg
        }
    }
}
