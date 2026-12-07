import SwiftUI
import WidgetKit

@main
struct ClaudeUsageApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// The app is only a setup screen: test your URL here, then add the widget.
struct ContentView: View {
    @AppStorage("lastTestedURL") private var url = ""
    @State private var snapshot: UsageSnapshot?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://api.github.com/gists/…", text: $url, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        if let s = UIPasteboard.general.string { url = s }
                    } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                    Button {
                        Task { await test() }
                    } label: {
                        if loading { ProgressView() } else { Label("Test URL", systemImage: "arrow.clockwise") }
                    }
                    .disabled(url.isEmpty || loading)
                } header: {
                    Text("Usage URL")
                } footer: {
                    Text("Run setup-iphone-sync.ps1 on your PC once. It prints this URL.")
                }

                if let snapshot {
                    Section("Latest numbers") {
                        UsageBarRow(title: "Current session (5h)", window: snapshot.fiveHour, date: .now)
                        UsageBarRow(title: "Weekly (7 days)", window: snapshot.sevenDay, date: .now)
                        LabeledContent("Updated") { Text(snapshot.updatedAt, style: .relative) + Text(" ago") }
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }

                Section("Add the widget") {
                    Text("1. Copy the URL above (it works, if the test shows numbers).")
                    Text("2. Long-press your Home Screen or Lock Screen, tap Edit > Add Widget, and pick Claude Usage.")
                    Text("3. Long-press the widget, tap Edit Widget, and paste the URL.")
                }
                .font(.callout)

                Section {
                    Text("Numbers come from Claude Code on your PC. They refresh after each Claude Code reply, and the widget checks about every 15 minutes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Claude Usage")
        }
    }

    private func test() async {
        loading = true
        defer { loading = false }
        do {
            snapshot = try await UsageClient.fetch(from: url)
            error = nil
            UIPasteboard.general.string = url.trimmingCharacters(in: .whitespacesAndNewlines)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            snapshot = nil
            self.error = error.localizedDescription
        }
    }
}
