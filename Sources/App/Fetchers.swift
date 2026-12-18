import Foundation

struct FetchError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private func parseISODate(_ value: Any?) -> Date? {
    guard let string = value as? String else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: string) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: string)
}

private func number(_ value: Any?) -> Double? {
    (value as? NSNumber)?.doubleValue
}

private func getJSON(_ request: URLRequest, service: String, reloginHint: String) async throws -> [String: Any] {
    var request = request
    request.timeoutInterval = 20
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    switch status {
    case 200: break
    case 401, 403: throw FetchError("\(service) login expired. \(reloginHint)")
    case 429: throw FetchError("\(service) is rate limiting usage checks. Will retry.")
    default: throw FetchError("\(service) returned HTTP \(status).")
    }
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw FetchError("\(service) sent an unexpected response.")
    }
    return json
}

// MARK: - Claude

/// Reads the OAuth token Claude Code keeps in the login keychain and asks the
/// usage endpoint Claude Code's /usage screen uses. Read-only: it never
/// refreshes or rewrites the token, so it can't interfere with Claude Code.
struct ClaudeFetcher {
    static let reloginHint = "Run `claude` in a terminal to refresh it."

    func fetch() async throws -> ProviderUsage {
        let creds = try readCredentials()
        guard let oauth = creds["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else {
            throw FetchError("No Claude Code login found. Run `claude` and sign in.")
        }
        if let expires = number(oauth["expiresAt"]), Date(timeIntervalSince1970: expires / 1000) < Date() {
            throw FetchError("Claude login expired. \(Self.reloginHint)")
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("ai-usage-widget/1.0", forHTTPHeaderField: "User-Agent")
        let json = try await getJSON(request, service: "Claude", reloginHint: Self.reloginHint)

        let keys: [(key: String, label: String, short: String)] = [
            ("five_hour", "5-hour session", "5h"),
            ("seven_day", "Weekly", "Week"),
            ("seven_day_opus", "Weekly · Opus", "Opus"),
            ("seven_day_sonnet", "Weekly · Sonnet", "Sonnet"),
        ]
        let windows: [UsageWindow] = keys.compactMap { entry in
            guard let w = json[entry.key] as? [String: Any], let used = number(w["utilization"]) else { return nil }
            return UsageWindow(label: entry.label, shortLabel: entry.short, usedPercent: used,
                               resetsAt: parseISODate(w["resets_at"]))
        }
        guard !windows.isEmpty else { throw FetchError("Claude sent no usage windows.") }

        return ProviderUsage(id: "claude", name: "Claude", plan: planName(oauth), detail: nil,
                             windows: windows, fetchedAt: Date(), error: nil)
    }

    private func planName(_ oauth: [String: Any]) -> String? {
        let tier = (oauth["rateLimitTier"] as? String ?? "").lowercased()
        if tier.contains("20x") { return "Max 20x" }
        if tier.contains("5x") { return "Max 5x" }
        guard let type = oauth["subscriptionType"] as? String, !type.isEmpty else { return nil }
        return type.prefix(1).uppercased() + type.dropFirst()
    }

    private func readCredentials() throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FetchError("No Claude Code login found in the keychain. Run `claude` and sign in.")
        }
        return json
    }
}

// MARK: - ChatGPT (Codex)

/// Reads the ChatGPT login the Codex CLI keeps in ~/.codex/auth.json and asks
/// the endpoint behind Codex's /status screen for the plan's rate-limit windows.
struct ChatGPTFetcher {
    static let reloginHint = "Run `codex` in a terminal to refresh it."

    func fetch() async throws -> ProviderUsage {
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? SharedStore.realHome.appendingPathComponent(".codex")
        let authURL = codexHome.appendingPathComponent("auth.json")
        guard let data = try? Data(contentsOf: authURL),
              let auth = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FetchError("No Codex login found. Run `codex` and sign in with ChatGPT.")
        }
        guard let tokens = auth["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String else {
            throw FetchError("Codex isn't signed in with ChatGPT. Run `codex login`.")
        }

        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let account = tokens["account_id"] as? String {
            request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        request.setValue("codex-cli", forHTTPHeaderField: "User-Agent")
        let json = try await getJSON(request, service: "ChatGPT", reloginHint: Self.reloginHint)

        var windows: [UsageWindow] = []
        if let limits = json["rate_limit"] as? [String: Any] {
            for key in ["primary_window", "secondary_window"] {
                guard let w = limits[key] as? [String: Any], let used = number(w["used_percent"]) else { continue }
                let (label, short) = windowLabels(seconds: number(w["limit_window_seconds"]))
                let reset = number(w["reset_at"]).map { Date(timeIntervalSince1970: $0) }
                windows.append(UsageWindow(label: label, shortLabel: short, usedPercent: used, resetsAt: reset))
            }
        }
        guard !windows.isEmpty else { throw FetchError("ChatGPT sent no usage windows.") }

        let plan = (json["plan_type"] as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return ProviderUsage(id: "chatgpt", name: "ChatGPT", plan: plan, detail: "Codex",
                             windows: windows, fetchedAt: Date(), error: nil)
    }

    private func windowLabels(seconds: Double?) -> (String, String) {
        guard let s = seconds, s > 0 else { return ("Limit", "Limit") }
        let hours = Int((s / 3600).rounded())
        if hours == 168 { return ("Weekly", "Week") }
        if hours < 24 { return ("\(hours)-hour session", "\(hours)h") }
        let days = Int((s / 86_400).rounded())
        return ("\(days)-day", "\(days)d")
    }
}
