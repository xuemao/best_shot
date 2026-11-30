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
    /// Index of the photo shown in the main pager (and the viewer); starts on the AI pick.
    var pageIndex = 0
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
            pageIndex = next.photos.firstIndex { $0.id == next.bestID } ?? 0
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

    /// The selector circle on a photo (D11): keep ↔ don't keep.
    func toggleKeep(_ id: String) {
        selection?.toggle(id)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func skip() async {
        guard let batch = currentBatch, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let ids = batch.photos.map(\.id)
        pipeline?.noteReviewed(ids)
        await env.history.recordSkip(assetIDs: ids, firstPhotoDate: batch.photos.first?.creationDate ?? .now)
        await env.history.recordReview(action: "skipped", assetCount: ids.count, chosenID: batch.bestID,
                                       aiChosenID: batch.bestID, keptCount: ids.count,
                                       sceneType: batch.sceneType.rawValue, bytesFreed: 0)
        env.historyVersion += 1
        summary.reviewed += 1
        pipeline?.batchConsumed()
        advance()
    }

    /// Keep the selected photos, delete the rest.
    func confirm() async {
        guard let batch = currentBatch, let selection, selection.canConfirm(in: batch.photos) else { return }
        let deletable = selection.toDelete(in: batch.photos).map(\.id)
        await finishBatch(batch, deleting: deletable, action: "confirmed",
                          chosenID: selection.chosenID(in: batch.photos) ?? "",
                          keptCount: selection.keptIndexes(in: batch.photos).count, deleteAll: false)
    }

    /// Delete every photo in the batch, including the best (D9). Photos that can't be deleted stay.
    func deleteAll() async {
        guard let batch = currentBatch else { return }
        let deletable = batch.photos.filter(\.canDelete).map(\.id)
        await finishBatch(batch, deleting: deletable, action: "deletedAll", chosenID: "",
                          keptCount: batch.photos.count - deletable.count, deleteAll: true)
    }

    /// Shared by Confirm and Delete all: one system prompt, then record and advance.
    /// On cancel, stay on this batch and record nothing (§4.2).
    private func finishBatch(_ batch: AnalyzedBatch, deleting deletable: [String], action: String,
                             chosenID: String, keptCount: Int, deleteAll: Bool) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let keptIDs = batch.photos.map(\.id).filter { !deletable.contains($0) }
        let dryRun = env.settings.dryRunDelete
        do {
            switch try await DeletionService.delete(deletable, dryRun: dryRun) {
            case .cancelled:
                return
            case .deleted(let count, let bytes):
                if !dryRun { await env.cache.remove(deletable) }
                // Everything left in the batch was reviewed; don't ask about it again (D8).
                if !keptIDs.isEmpty {
                    await env.history.recordKept(assetIDs: keptIDs)
                    pipeline?.noteReviewed(keptIDs)
                }
                env.historyVersion += 1
                await env.history.recordReview(action: action, assetCount: batch.photos.count, chosenID: chosenID,
                                               aiChosenID: batch.bestID, keptCount: keptCount,
                                               sceneType: batch.sceneType.rawValue, bytesFreed: bytes)
                summary.reviewed += 1
                summary.deleted += count
                summary.bytesFreed += bytes
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                toast = Self.toastText(deleted: count, kept: keptCount, deleteAll: deleteAll, dryRun: dryRun)
                pipeline?.batchConsumed()
                advance()
            }
        } catch {
            errorMessage = "Couldn't delete: \(error.localizedDescription)"
        }
    }

    private static func toastText(deleted: Int, kept: Int, deleteAll: Bool, dryRun: Bool) -> String {
        if deleted == 0 { return "Kept all \(kept) photos" }
        let what = deleteAll && kept == 0 ? "all \(deleted) photos" : "\(deleted) \(deleted == 1 ? "photo" : "photos")"
        return dryRun ? "Dry run: would delete \(what)" : "Deleted \(what) · Recover in Photos › Recently Deleted"
    }

    private func saveLastRun() {
        guard summary.reviewed > 0 else { return }
        LastRunInfo(date: .now, batches: summary.reviewed, bytesFreed: summary.bytesFreed).save()
    }
}
