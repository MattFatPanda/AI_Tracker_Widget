import AppKit
import Foundation
import ServiceManagement
import WidgetKit

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot
    @Published private(set) var isRefreshing = false
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    static let refreshInterval: TimeInterval = 5 * 60

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    init() {
        snapshot = SharedStore.load() ?? UsageSnapshot(updatedAt: .distantPast, providers: [])
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000) // let the network come back
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// The lowest remaining percentage across every window, for the menu bar label.
    var lowestRemaining: Int? {
        snapshot.providers.flatMap(\.windows).map(\.remainingPercent).min().map { Int($0.rounded()) }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let claude = result { try await ClaudeFetcher().fetch() }
        async let chatgpt = result { try await ChatGPTFetcher().fetch() }
        let results: [(id: String, name: String, result: Result<ProviderUsage, Error>)] = [
            ("claude", "Claude", await claude),
            ("chatgpt", "ChatGPT", await chatgpt),
        ]

        let providers = results.map { item -> ProviderUsage in
            switch item.result {
            case .success(let usage):
                return usage
            case .failure(let error):
                // Keep the last good numbers so the widget still shows something useful.
                var old = snapshot.providers.first { $0.id == item.id }
                    ?? ProviderUsage(id: item.id, name: item.name, plan: nil, detail: nil, windows: [], fetchedAt: nil, error: nil)
                old.error = error.localizedDescription
                return old
            }
        }

        snapshot = UsageSnapshot(updatedAt: Date(), providers: providers)
        do {
            try SharedStore.save(snapshot)
        } catch {
            NSLog("AI Usage Tracker: could not save snapshot: \(error)")
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("AI Usage Tracker: launch at login change failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func result(_ body: @escaping () async throws -> ProviderUsage) async -> Result<ProviderUsage, Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }
}
