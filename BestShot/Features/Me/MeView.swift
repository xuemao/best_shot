import SwiftUI

@MainActor
@Observable
final class MeViewModel {
    var skippedCount = 0

    func refresh(_ env: AppEnvironment) async {
        skippedCount = await env.history.skippedBatchCount()
    }

    func clearSkipped(_ env: AppEnvironment) async {
        await env.history.clearSkipped()
        env.historyVersion += 1
        await refresh(env)
    }
}

struct MeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var model = MeViewModel()
    @State private var confirmClear = false
    @State private var versionTaps = 0
    @AppStorage("debugUnlocked") private var debugUnlocked = false
    @State private var toast: String?

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        List {
            Section {
                Label("Guest", systemImage: "person.crop.circle")
                    .font(.title3)
            }

            Section {
                LabeledContent("Skipped batches remembered", value: "\(model.skippedCount)")
                Button("Clear skipped batches", role: .destructive) { confirmClear = true }
                    .disabled(model.skippedCount == 0)
            } header: {
                Text("Review history")
            } footer: {
                Text("Skipped batches are hidden in later scans. Clear to see them again.")
            }

            Section("About") {
                Label("Privacy: all processing happens on your device", systemImage: "lock.shield")
                Text(versionString)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        versionTaps += 1
                        if versionTaps >= 7 && !debugUnlocked {
                            debugUnlocked = true
                            toast = "Debug settings unlocked"
                        }
                    }
            }

            if debugUnlocked {
                Section("Debug") {
                    NavigationLink("Debug settings") { DebugSettingsView() }
                    NavigationLink("Calibration tool") { CalibrationView() }
                }
            }
        }
        .navigationTitle("Me")
        .confirmationDialog("Clear \(model.skippedCount) skipped \(model.skippedCount == 1 ? "batch" : "batches")? They'll appear again the next time you scan.",
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                Task {
                    await model.clearSkipped(env)
                    toast = "Skipped batches cleared"
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: env.historyVersion) { await model.refresh(env) }
        .toast($toast)
    }
}
