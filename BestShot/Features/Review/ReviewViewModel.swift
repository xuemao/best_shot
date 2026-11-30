import Foundation
import Observation
import UIKit
import BestShotCore

@MainActor
@Observable
final class ReviewViewModel {
    enum Phase {
        case scanning(ScanProgress)
        case reviewing(AnalyzedBatch)
        case waitingForMore(ScanProgress)
        case done(Summary)
    }

    struct Summary {
        var reviewed = 0
        var deleted = 0
        var bytesFreed: Int64 = 0
        var hiddenSkipped = 0
    }

    private(set) var phase: Phase = .scanning(.zero)
    private(set) var batchNumber = 0
    private(set) var progress = ScanProgress.zero
    private(set) var scanFinished = false
    private(set) var isWorking = false
    private(set) var selection: KeepSelection?
    var toast: String?
    var errorMessage: String?

    private var queue: [AnalyzedBatch] = []
    private var summary = Summary()
    private var pipeline: ScanPipeline?
    private var consumeTask: Task<Void, Never>?
    private let env: AppEnvironment
    private var started = false
    private(set) var start: Date?
    private var stopped = false

    init(env: AppEnvironment) {
        self.env = env
    }

    var currentBatch: AnalyzedBatch? {
        if case .reviewing(let b) = phase { return b }
        return nil
    }

    var currentBestID: String? { selection?.bestID ?? currentBatch?.bestID }

    var dryRun: Bool { env.settings.dryRunDelete }

    // MARK: - Lifecycle

    func start(since: Date?) {
        guard !started else { return }
        started = true
        start = since
        UIApplication.shared.isIdleTimerDisabled = true
        let settings = env.settings
        let reasoner: Reasoner = settings.useFoundationModels ? FoundationModelReasoner() : TemplateReasonerAdapter()
        let pipeline = ScanPipeline(cache: env.cache, history: env.history, config: settings.config, reasoner: reasoner)
        self.pipeline = pipeline
        let stream = pipeline.events(since: since)
        consumeTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                self.handle(event)
            }
            self?.streamEnded()
        }
    }

    /// The scan stream can end without `.finished` (cancelled, or the scan task exited early).
    /// Never leave the user on "Finding the next batch…" with nothing coming.
    private func streamEnded() {
        guard !stopped, !scanFinished else { return }
        print("Scan stream ended early at \(progress.scanned)/\(progress.total)")
        scanFinished = true
        if currentBatch == nil {
            advance()
            errorMessage = "Scanning stopped early (\(progress.scanned) of \(progress.total) photos). Start again to continue; already-scanned photos are cached."
        }
    }

    /// Back / leaving mid-flow: stop the pipeline. The current batch is NOT recorded as skipped.
    func stop() {
        guard !stopped else { return }
        stopped = true
        pipeline?.cancel()
        consumeTask?.cancel()
        ImageLoader.shared.stopCachingAll()
        UIApplication.shared.isIdleTimerDisabled = false
        saveLastRun()
    }

    private func handle(_ event: PipelineEvent) {
        switch event {
        case .progress(let p):
            progress = p
            summary.hiddenSkipped = p.hiddenSkipped
            switch phase {
            case .scanning: phase = .scanning(p)
            case .waitingForMore: phase = .waitingForMore(p)
            default: break
            }
        case .batch(let batch, let p):
            progress = p
            summary.hiddenSkipped = p.hiddenSkipped
            queue.append(batch)
            prefetch(batch)
            if case .reviewing = phase { return }
            if case .done = phase { return }
            advance()
        case .finished(let p):
            progress = p
            summary.hiddenSkipped = p.hiddenSkipped
            scanFinished = true
            if currentBatch == nil { advance() }
        }
    }

    private func advance() {
        selection = nil
        if !queue.isEmpty {
            let next = queue.removeFirst()
            batchNumber += 1
            selection = KeepSelection(aiBestID: next.bestID)
            phase = .reviewing(next)
        } else if scanFinished {
            phase = .done(summary)
            UIApplication.shared.isIdleTimerDisabled = false
            saveLastRun()
        } else {
            phase = .waitingForMore(progress)
        }
    }

    private func prefetch(_ batch: AnalyzedBatch) {
        let assets = PhotoLibraryService.assets(for: batch.photos.map(\.id))
        ImageLoader.shared.startCaching(assets, targetSize: ImageLoader.Size.thumbnail)
    }

    // MARK: - Actions

    func setBest(_ id: String) {
        selection?.setBest(id)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Mark / unmark a non-best photo to keep as well (§4.2 "Keep too").
    func toggleKeep(_ id: String) {
        selection?.toggleKeep(id)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func skip() async {
        guard let batch = currentBatch, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let ids = batch.photos.map(\.id)
        pipeline?.noteReviewed(ids)
        await env.history.recordSkip(assetIDs: ids, firstPhotoDate: batch.photos.first?.creationDate ?? .now)
        await env.history.recordReview(action: "skipped", assetCount: ids.count, chosenID: currentBestID ?? batch.bestID,
                                       aiChosenID: batch.bestID, keptCount: ids.count,
                                       sceneType: batch.sceneType.rawValue, bytesFreed: 0)
        env.historyVersion += 1
        summary.reviewed += 1
        pipeline?.batchConsumed()
        advance()
    }

    func confirm() async {
        guard let batch = currentBatch, let selection, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let deletable = selection.toDelete(in: batch.photos).map(\.id)
        let keptIDs = batch.photos.map(\.id).filter { !deletable.contains($0) }
        let keptCount = selection.keptIDs.count
        do {
            let outcome = try await DeletionService.delete(deletable, dryRun: env.settings.dryRunDelete)
            switch outcome {
            case .cancelled:
                return   // stay on this batch, record nothing (§4.2)
            case .deleted(let count, let bytes):
                if !env.settings.dryRunDelete { await env.cache.remove(deletable) }
                // Everything left in the batch was reviewed; don't ask about it again (D8).
                await env.history.recordKept(assetIDs: keptIDs)
                pipeline?.noteReviewed(keptIDs)
                env.historyVersion += 1
                await env.history.recordReview(action: "confirmed", assetCount: batch.photos.count,
                                               chosenID: selection.bestID, aiChosenID: batch.bestID,
                                               keptCount: keptCount, sceneType: batch.sceneType.rawValue,
                                               bytesFreed: bytes)
                summary.reviewed += 1
                summary.deleted += count
                summary.bytesFreed += bytes
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                let noun = count == 1 ? "photo" : "photos"
                if count == 0 {
                    toast = "Kept all \(keptCount) photos"
                } else {
                    toast = env.settings.dryRunDelete
                        ? "Dry run: would delete \(count) \(noun)"
                        : "Deleted \(count) \(noun) · Recover in Photos › Recently Deleted"
                }
                pipeline?.batchConsumed()
                advance()
            }
        } catch {
            errorMessage = "Couldn't delete: \(error.localizedDescription)"
        }
    }

    private func saveLastRun() {
        guard summary.reviewed > 0 else { return }
        LastRunInfo(date: .now, batches: summary.reviewed, bytesFreed: summary.bytesFreed).save()
    }
}
