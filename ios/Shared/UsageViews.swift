import SwiftUI

// Shared by the app and the widget.

let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)

func tint(_ percent: Double) -> Color {
    switch UsageStyle.level(for: percent) {
    case .critical: return .red
    case .warning: return .orange
    case .normal: return claudeOrange
    }
}

struct UsageBarRow: View {
    let title: String
    let window: UsageWindow?
    let date: Date
    var compact = false

    var body: some View {
        let pct = window?.percent(at: date) ?? 0
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(window == nil ? "--" : "\(Int(pct.rounded()))%")
                    .font(compact ? .subheadline.bold() : .headline).monospacedDigit()
            }
            ProgressView(value: pct, total: 100).tint(tint(pct))
            resetText.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private var resetText: some View {
        if let window, let resetsAt = window.resetsAt, !window.hasReset(at: date) {
            Text("Resets in \(resetsAt, style: .relative)")
        } else if window != nil {
            Text("Reset. Fresh window.")
        } else {
            Text("No data yet")
        }
    }
}
