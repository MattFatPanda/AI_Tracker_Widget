import SwiftUI

extension ProviderUsage {
    var tint: Color {
        id == "claude" ? Color(red: 0.85, green: 0.47, blue: 0.34) : Color(red: 0.25, green: 0.66, blue: 0.56)
    }
}

extension UsageWindow {
    /// Green while plenty is left, amber when getting low, red when nearly out.
    var levelColor: Color {
        switch remainingPercent {
        case 50...: return .green
        case 20..<50: return .orange
        default: return .red
        }
    }
}

struct UsageBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(color)
                    .frame(width: max(height, geo.size.width * CGFloat(min(1, max(0, fraction)))))
                    .opacity(fraction <= 0 ? 0 : 1)
            }
        }
        .frame(height: height)
    }
}

/// "Resets in 2 hr, 14 min", which keeps counting down by itself inside a widget.
struct ResetText: View {
    let date: Date?

    var body: some View {
        if let date, date > Date() {
            (Text("Resets in ") + Text(date, style: .relative))
        } else if date != nil {
            Text("Reset due")
        } else {
            Text(" ")
        }
    }
}

struct WindowRow: View {
    let window: UsageWindow
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(compact ? window.shortLabel : window.label)
                    .font(compact ? .caption2 : .caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("\(Int(window.remainingPercent.rounded()))%")
                    .font(compact ? .caption.weight(.semibold) : .callout.weight(.semibold))
                    .monospacedDigit()
                + Text(compact ? "" : " left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            UsageBar(fraction: window.remainingPercent / 100, color: window.levelColor, height: compact ? 4 : 6)
            if !compact {
                ResetText(date: window.resetsAt)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

struct ProviderHeader: View {
    let provider: ProviderUsage
    var showPlan = true

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(provider.tint).frame(width: 7, height: 7)
            Text(provider.name).font(.headline).lineLimit(1)
            if showPlan, let plan = provider.plan {
                Text([plan, provider.detail].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if provider.error != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
}
