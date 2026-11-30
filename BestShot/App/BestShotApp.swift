import SwiftUI
import SwiftData

@main
struct BestShotApp: App {
    @State private var env = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(env)
                .environment(env.settings)
                .task { await env.housekeeping() }
        }
    }
}

/// Shared services. Created once at launch.
@MainActor
@Observable
final class AppEnvironment {
    let container: ModelContainer
    let history: ReviewHistoryStore
    let cache: FeatureCache
    let settings = SettingsStore()
    /// Bumped whenever skip memory changes, so views can refresh counts.
    var historyVersion = 0

    init() {
        do {
            container = try ModelContainer(for: Schema(AppSchema.models))
        } catch {
            fatalError("Could not create SwiftData container: \(error)")
        }
        history = ReviewHistoryStore(modelContainer: container)
        cache = FeatureCache(modelContainer: container)
    }

    /// Lazy launch housekeeping (§7.9): drop skip/kept rows for photos that no longer exist.
    func housekeeping() async {
        guard PhotoLibraryService.authorizationStatus == .authorized else { return }
        let ids = await history.reviewedAssetIDs()
        let missing = await Task.detached { PhotoLibraryService.missingIDs(ids) }.value
        await history.removeMissingAssets(missing)
    }
}
