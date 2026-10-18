import SwiftUI
import ServiceManagement

@main
struct SiteViewsApp: App {
    @StateObject private var stats = Stats()

    init() {
        // `SiteViews --check` prints the total and exits, for testing the setup from a terminal.
        if CommandLine.arguments.contains("--check") { Check.run() }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(stats: stats)
        } label: {
            MenuLabel(stats: stats)
        }
        .menuBarExtraStyle(.window)
    }
}

func formatted(_ n: Int) -> String { n.formatted(.number) }

struct MenuLabel: View {
    @ObservedObject var stats: Stats
    @State private var started = false
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "eye")
            Text(stats.views.map(formatted) ?? "–").monospacedDigit()
        }
        .task {
            if !started { started = true; stats.start() }
        }
    }
}

struct Panel: View {
    @ObservedObject var stats: Stats
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "eye").foregroundStyle(.secondary)
                Text(stats.site?.host ?? "SiteViews").font(.system(size: 13, weight: .semibold))
                Spacer()
                if stats.loading { ProgressView().controlSize(.small) }
            }

            if stats.ready { totals } else { Setup(stats: stats) }

            Divider()

            HStack {
                Button { stats.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(!stats.ready || stats.loading)
                if let site = stats.site {
                    Button { NSWorkspace.shared.open(site.dashboard) } label: { Label("Dashboard", systemImage: "chart.bar") }
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))

            HStack {
                Toggle("Open at login", isOn: Binding(get: { atLogin }, set: setLogin))
                    .toggleStyle(.switch).controlSize(.mini)
                Spacer()
                if stats.ready {
                    Button("Reset", action: stats.reset)
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11))
        }
        .padding(14)
        .frame(width: 280)
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(stats.views.map(formatted) ?? "–")
                    .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                Text("views").foregroundStyle(.secondary)
            }
            if let site = stats.site {
                Text("\(stats.visits.map(formatted) ?? "–") visits since \(site.since.formatted(date: .abbreviated, time: .omitted))")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let e = stats.error {
                Text(e).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Button("Reset and set up again", action: stats.reset)
                    .buttonStyle(.link).font(.system(size: 11))
            } else if let u = stats.updated {
                Text("Updated \(u.formatted(.relative(presentation: .named)))")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            atLogin = on
        } catch {
            atLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// First-run form: site, Cloudflare account ID, start date and API token.
struct Setup: View {
    @ObservedObject var stats: Stats
    @State private var host = Site.load()?.host ?? ""
    @State private var account = Site.load()?.account ?? ""
    @State private var since = Site.load()?.since ?? Calendar.current.startOfDay(for: Date())
    @State private var token = ""
    @State private var problem: String?
    @State private var verifying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Count page views from Cloudflare Web Analytics.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Site, e.g. example.com", text: $host).textFieldStyle(.roundedBorder)
            TextField("Cloudflare account ID", text: $account).textFieldStyle(.roundedBorder)
            SecureField("API token (Account Analytics: Read)", text: $token)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            DatePicker("Count from", selection: $since, in: ...Date(), displayedComponents: .date)
                .font(.system(size: 11))
            if let p = problem {
                Text(p).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Link("Create a token", destination: URL(string: "https://dash.cloudflare.com/profile/api-tokens")!)
                    .font(.system(size: 11))
                Spacer()
                if verifying { ProgressView().controlSize(.small) }
                Button("Save", action: save).disabled(verifying || [host, account, token].contains { trimmed($0).isEmpty })
            }
        }
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Checks everything with Cloudflare before keeping it, so a wrong paste never gets saved.
    private func save() {
        var h = trimmed(host).lowercased()
        for prefix in ["https://", "http://"] where h.hasPrefix(prefix) { h.removeFirst(prefix.count) }
        h = h.split(separator: "/").first.map(String.init) ?? h
        let a = trimmed(account), t = trimmed(token)

        if t.contains("cloudflareinsights") || t.contains("<script") {
            problem = "That's the Web Analytics snippet. Paste an API token instead (one string, about 40 characters)."
            return
        }
        if t.contains(where: \.isWhitespace) || t.count < 30 {
            problem = "That doesn't look like an API token. It should be one string of about 40 characters."
            return
        }
        if a.count != 32 || !a.allSatisfy(\.isHexDigit) {
            problem = "The account ID is 32 characters (0-9, a-f). It's in your dashboard URL: dash.cloudflare.com/<account ID>/…"
            return
        }

        let site = Site(host: h, account: a, since: Calendar.current.startOfDay(for: since))
        verifying = true; problem = nil
        Task {
            if let p = await Token.verify(t, site: site) {
                problem = p
            } else {
                site.save(); Token.save(t)
                stats.site = site; token = ""
                stats.refresh()
            }
            verifying = false
        }
    }
}

enum Check {
    static func run() {
        guard let site = Site.load() else { print("not set up"); exit(1) }
        guard let token = Token.read() else { print("no token saved"); exit(1) }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let (v, s, _) = try await Stats.total(site: site, token: token, cache: [:])
                print("\(site.host): views \(v), visits \(s)")
            } catch {
                print("error: \(error.localizedDescription)")
            }
            done.signal()
        }
        done.wait()
        exit(0)
    }
}
