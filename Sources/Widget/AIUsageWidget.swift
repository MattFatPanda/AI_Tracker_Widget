import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
}

struct UsageTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        let data = context.isPreview ? (SharedStore.load() ?? .sample) : SharedStore.load()
        completion(UsageEntry(date: Date(), snapshot: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        // The menu bar app reloads the widget after each fetch; this is a fallback re-read.
        let now = Date()
        let entry = UsageEntry(date: now, snapshot: SharedStore.load())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(10 * 60))))
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, !snapshot.providers.isEmpty {
                switch family {
                case .systemSmall: SmallView(snapshot: snapshot)
                case .systemLarge: LargeView(snapshot: snapshot)
                default: MediumView(snapshot: snapshot)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.33percent").font(.title2)
                    Text("Open the AI Usage Tracker app to start tracking.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

/// Small: both services, with two thin bars each.
private struct SmallView: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(snapshot.providers) { provider in
                VStack(alignment: .leading, spacing: 4) {
                    ProviderHeader(provider: provider, showPlan: false)
                        .font(.subheadline)
                    ForEach(provider.windows.prefix(2)) { WindowRow(window: $0, compact: true) }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Medium: one column per service, with reset countdowns.
private struct MediumView: View {
    let snapshot: UsageSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(snapshot.providers) { provider in
                VStack(alignment: .leading, spacing: 7) {
                    ProviderHeader(provider: provider)
                    ForEach(provider.windows.prefix(2)) { WindowRow(window: $0) }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Large: everything, including extra model-specific windows and errors.
private struct LargeView: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(snapshot.providers) { provider in
                VStack(alignment: .leading, spacing: 8) {
                    ProviderHeader(provider: provider)
                    ForEach(provider.windows) { WindowRow(window: $0) }
                    if let error = provider.error {
                        Text(error).font(.caption2).foregroundStyle(.orange).lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 0)
            (Text("Updated ") + Text(snapshot.updatedAt, style: .relative) + Text(" ago"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

struct AIUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AIUsageWidget", provider: UsageTimelineProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("AI Usage Tracker")
        .description("How much of your Claude and ChatGPT limits you have left.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct AIUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        AIUsageWidget()
    }
}
