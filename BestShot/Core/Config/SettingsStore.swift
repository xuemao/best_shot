import Foundation
import Observation
import BestShotCore

/// Persists TuningConfig and developer flags in UserDefaults. Edited from the hidden Debug screen.
@MainActor
@Observable
final class SettingsStore {
    private static let configKey = "tuningConfig.v1"
    private static let dryRunKey = "dryRunDelete"
    private static let infoPanelKey = "showInfoPanel"
    private static let useFMKey = "useFoundationModels"

    var config: TuningConfig {
        didSet { save() }
    }

    /// When on, Confirm logs instead of deleting. ON by default so nothing is deleted until you're ready.
    var dryRunDelete: Bool {
        didSet { UserDefaults.standard.set(dryRunDelete, forKey: Self.dryRunKey) }
    }

    var showInfoPanel: Bool {
        didSet { UserDefaults.standard.set(showInfoPanel, forKey: Self.infoPanelKey) }
    }

    var useFoundationModels: Bool {
        didSet { UserDefaults.standard.set(useFoundationModels, forKey: Self.useFMKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(TuningConfig.self, from: data) {
            config = decoded
        } else {
            config = TuningConfig()
        }
        dryRunDelete = defaults.object(forKey: Self.dryRunKey) as? Bool ?? true
        showInfoPanel = defaults.bool(forKey: Self.infoPanelKey)
        useFoundationModels = defaults.object(forKey: Self.useFMKey) as? Bool ?? true
    }

    func resetConfig() {
        config = TuningConfig()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
    }
}

/// Stats shown under the Home button ("Last run: …").
struct LastRunInfo: Codable {
    var date: Date
    var batches: Int
    var bytesFreed: Int64

    private static let key = "lastRunInfo"

    static func load() -> LastRunInfo? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(LastRunInfo.self, from: $0) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
