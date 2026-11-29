import SwiftUI
import BestShotCore

/// Hidden developer settings (§4.4): thresholds, weights, dry run, caches.
struct DebugSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(SettingsStore.self) private var settings
    @State private var cacheCount = 0
    @State private var agreement: String = "–"
    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Dry-run delete", isOn: $settings.dryRunDelete)
                Toggle("Show signal info in viewer", isOn: $settings.showInfoPanel)
                Toggle("Use Apple Intelligence reasons", isOn: $settings.useFoundationModels)
                LabeledContent("Apple Intelligence", value: FoundationModelReasoner.availabilityDescription)
            } header: {
                Text("Behavior")
            } footer: {
                Text("With dry run ON, Confirm only logs what it would delete. Turn it OFF when you trust the picks.")
            }

            Section("Segmentation") {
                slider("Similarity threshold T", value: $settings.config.simThreshold, range: 0.05...1.5, step: 0.01)
                slider("Anchor factor", value: $settings.config.anchorFactor, range: 1...2, step: 0.05)
                slider("Max gap (s)", value: $settings.config.maxGapSeconds, range: 5...120, step: 1, format: "%.0f")
                slider("Max GPS distance (m)", value: $settings.config.maxGeoMeters, range: 10...500, step: 5, format: "%.0f")
                Stepper("Max batch: \(settings.config.maxBatch)", value: $settings.config.maxBatch, in: 2...60)
            }

            Section("Penalties & confidence") {
                slider("Eyes closed ×", value: $settings.config.closedEyesPenalty, range: 0.1...1, step: 0.05)
                slider("Severe blur fraction", value: $settings.config.severeBlurFraction, range: 0...1, step: 0.05)
                slider("Missing person ×", value: $settings.config.missingPersonPenalty, range: 0.1...1, step: 0.05)
                slider("Close-call margin", value: $settings.config.closeCallMargin, range: 0...0.3, step: 0.01)
            }

            ForEach(SceneType.allCases, id: \.self) { scene in
                Section("Weights: \(scene.displayName)") {
                    ForEach(SignalKind.allCases, id: \.self) { kind in
                        slider(kind.displayName, value: weightBinding(scene, kind), range: 0...1, step: 0.05)
                    }
                }
            }

            Section("Data") {
                LabeledContent("Cached features", value: "\(cacheCount)")
                LabeledContent("AI agreement", value: agreement)
                Button("Reset feature cache", role: .destructive) {
                    Task {
                        await env.cache.removeAll()
                        cacheCount = await env.cache.count()
                    }
                }
                Button("Reset tuning to defaults", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Debug")
        .task {
            cacheCount = await env.cache.count()
            if let a = await env.history.agreementRate() {
                agreement = "\(Int(a.rate * 100))% of \(a.total)"
            }
        }
        .confirmationDialog("Reset all tuning values?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { settings.resetConfig() }
        }
    }

    private func weightBinding(_ scene: SceneType, _ kind: SignalKind) -> Binding<Double> {
        Binding(get: { settings.config.weight(kind, for: scene) },
                set: { settings.config.weights[scene, default: [:]][kind] = $0 })
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                        format: String = "%.2f") -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}
