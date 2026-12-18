import SwiftUI

@main
struct AIUsageApp: App {
    @StateObject private var store = UsageStore()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(store: store)
        } label: {
            if let lowest = store.lowestRemaining {
                Label("\(lowest)%", systemImage: "gauge.with.dots.needle.33percent")
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "gauge.with.dots.needle.33percent")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuContent: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.snapshot.providers.isEmpty {
                Text(store.isRefreshing ? "Checking usage…" : "No usage data yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.snapshot.providers) { provider in
                VStack(alignment: .leading, spacing: 8) {
                    ProviderHeader(provider: provider)
                    ForEach(provider.windows) { WindowRow(window: $0) }
                    if let error = provider.error {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Divider()

            HStack {
                if store.snapshot.updatedAt > .distantPast {
                    (Text("Updated ") + Text(store.snapshot.updatedAt, style: .relative) + Text(" ago"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.refresh() }
                } label: {
                    if store.isRefreshing { ProgressView().controlSize(.small) } else { Text("Refresh") }
                }
                .disabled(store.isRefreshing)
            }

            Toggle("Open at login", isOn: Binding(
                get: { store.launchAtLogin },
                set: { store.setLaunchAtLogin($0) }
            ))
            .font(.callout)

            Text("Add the widget: right-click the desktop → Edit Widgets → search “AI Usage Tracker”.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button("Quit AI Usage Tracker") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 300)
    }
}
