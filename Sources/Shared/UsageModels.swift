import Foundation

/// One rate-limit window, e.g. the 5-hour session or the weekly cap.
struct UsageWindow: Codable, Hashable, Identifiable {
    var id: String { label }
    var label: String
    var shortLabel: String
    var usedPercent: Double
    var resetsAt: Date?

    var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

/// Usage for one subscription (Claude or ChatGPT).
struct ProviderUsage: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var plan: String?
    var detail: String?
    var windows: [UsageWindow]
    /// Time of the last successful fetch.
    var fetchedAt: Date?
    /// Set when the latest fetch failed. `windows` then holds the last good data.
    var error: String?
}

struct UsageSnapshot: Codable {
    var updatedAt: Date
    var providers: [ProviderUsage]

    static let sample = UsageSnapshot(
        updatedAt: Date(),
        providers: [
            ProviderUsage(id: "claude", name: "Claude", plan: "Pro", detail: nil, windows: [
                UsageWindow(label: "5-hour session", shortLabel: "5h", usedPercent: 22, resetsAt: Date().addingTimeInterval(9_000)),
                UsageWindow(label: "Weekly", shortLabel: "Week", usedPercent: 3, resetsAt: Date().addingTimeInterval(500_000)),
            ], fetchedAt: Date(), error: nil),
            ProviderUsage(id: "chatgpt", name: "ChatGPT", plan: "Plus", detail: "Codex", windows: [
                UsageWindow(label: "5-hour session", shortLabel: "5h", usedPercent: 63, resetsAt: Date().addingTimeInterval(9_600)),
                UsageWindow(label: "Weekly", shortLabel: "Week", usedPercent: 86, resetsAt: Date().addingTimeInterval(353_000)),
            ], fetchedAt: Date(), error: nil),
        ]
    )
}

/// The JSON file the menu bar app writes and the widget reads.
/// The widget is sandboxed, so it gets read access to this folder through a
/// home-relative temporary-exception entitlement (see Resources/Widget.entitlements).
enum SharedStore {
    static let folderName = "AIUsageWidget"

    /// The real home folder, even inside the widget's sandbox container.
    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var folderURL: URL {
        realHome.appendingPathComponent("Library/Application Support/\(folderName)", isDirectory: true)
    }

    static var fileURL: URL { folderURL.appendingPathComponent("usage.json") }

    static func load() -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }

    static func save(_ snapshot: UsageSnapshot) throws {
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }
}
