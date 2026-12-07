import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration (long-press the widget > Edit Widget)

struct UsageWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Claude usage"
    static var description = IntentDescription("Paste the URL that setup-iphone-sync.ps1 printed on your PC.")

    @Parameter(title: "Usage URL")
    var url: String?
}

// MARK: - Timeline

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
    let message: String?
}

struct UsageProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: .now, snapshot: .preview, message: nil)
    }

    func snapshot(for configuration: UsageWidgetIntent, in context: Context) async -> UsageEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration)
    }

    func timeline(for configuration: UsageWidgetIntent, in context: Context) async -> Timeline<UsageEntry> {
        let now = Date()
        let entry = await load(configuration)
        var entries = [entry]
        // Redraw exactly when a window resets so it drops back to 0% without waiting for the next fetch.
        if let s = entry.snapshot {
            for reset in [s.fiveHour?.resetsAt, s.sevenDay?.resetsAt].compactMap({ $0 })
            where reset > now && reset < now.addingTimeInterval(3600) {
                entries.append(UsageEntry(date: reset, snapshot: s, message: entry.message))
            }
        }
        entries.sort { $0.date < $1.date }
        // iOS decides the real refresh time; 15 minutes is the usual budget-friendly ask.
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    private func load(_ configuration: UsageWidgetIntent) async -> UsageEntry {
        guard let url = configuration.url, !url.isEmpty else {
            return UsageEntry(date: .now, snapshot: nil, message: "Long-press > Edit Widget and paste your usage URL.")
        }
        let cacheKey = "snapshot:" + url
        do {
            let snapshot = try await UsageClient.fetch(from: url)
            if let data = try? JSONEncoder().encode(snapshot) { UserDefaults.standard.set(data, forKey: cacheKey) }
            return UsageEntry(date: .now, snapshot: snapshot, message: nil)
        } catch {
            // Offline or rate limited: show the last numbers we had.
            if let data = UserDefaults.standard.data(forKey: cacheKey),
               let cached = try? JSONDecoder().decode(UsageSnapshot.self, from: data) {
                return UsageEntry(date: .now, snapshot: cached, message: nil)
            }
            return UsageEntry(date: .now, snapshot: nil, message: error.localizedDescription)
        }
    }
}

// MARK: - Views

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: card
        }
    }

    // Home screen (small / medium)
    @ViewBuilder private var card: some View {
        if let s = entry.snapshot {
            VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 10) {
                HStack {
                    Text("Claude").font(.caption.bold()).foregroundStyle(claudeOrange)
                    Spacer()
                    (Text(s.updatedAt, style: .relative) + Text(" ago")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
                if family == .systemSmall {
                    UsageBarRow(title: "5-hour", window: s.fiveHour, date: entry.date, compact: true)
                    UsageBarRow(title: "Weekly", window: s.sevenDay, date: entry.date, compact: true)
                } else {
                    HStack(spacing: 16) {
                        UsageBarRow(title: "Current session (5h)", window: s.fiveHour, date: entry.date)
                        UsageBarRow(title: "Weekly (7 days)", window: s.sevenDay, date: entry.date)
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Claude usage").font(.caption.bold()).foregroundStyle(claudeOrange)
                Text(entry.message ?? "No data yet").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // Lock screen
    private var circular: some View {
        let pct = entry.snapshot?.fiveHour?.percent(at: entry.date) ?? 0
        return Gauge(value: pct, in: 0...100) {
            Text("5h")
        } currentValueLabel: {
            Text("\(Int(pct.rounded()))")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var rectangular: some View {
        let five = entry.snapshot?.fiveHour?.percent(at: entry.date)
        let week = entry.snapshot?.sevenDay?.percent(at: entry.date)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Claude").font(.headline)
            Text("5h  \(five.map { "\(Int($0.rounded()))%" } ?? "--")")
            Text("Week  \(week.map { "\(Int($0.rounded()))%" } ?? "--")")
        }
    }

    private var inline: some View {
        let five = entry.snapshot?.fiveHour?.percent(at: entry.date)
        let week = entry.snapshot?.sevenDay?.percent(at: entry.date)
        return Text("Claude 5h \(five.map { "\(Int($0.rounded()))%" } ?? "--") · wk \(week.map { "\(Int($0.rounded()))%" } ?? "--")")
    }
}

// MARK: - Widget

struct ClaudeUsageWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ClaudeUsageWidget", intent: UsageWidgetIntent.self, provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Claude usage")
        .description("Your Claude plan's 5-hour and weekly limits.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct ClaudeUsageWidgetBundle: WidgetBundle {
    var body: some Widget { ClaudeUsageWidget() }
}

#Preview(as: .systemMedium) {
    ClaudeUsageWidget()
} timeline: {
    UsageEntry(date: .now, snapshot: .preview, message: nil)
}
