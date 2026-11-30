import Foundation
import Photos
import BestShotCore

enum PipelineEvent: Sendable {
    case progress(ScanProgress)
    case batch(AnalyzedBatch, ScanProgress)
    case finished(ScanProgress)
}

/// Streams analyzed batches while scanning continues (§7.4).
///
/// fetch → embeddings (cached or computed, up to 4 in parallel) → segmentation → skip filter
/// → quality analysis → ranking → reason → yield. Stays at most 3 batches ahead of the user.
final class ScanPipeline: @unchecked Sendable {
    private let cache: FeatureCache
    private let history: ReviewHistoryStore
    private let config: TuningConfig
    private let reasoner: Reasoner
    private let embedder: ImageEmbedder
    private let limiter = AheadLimiter(limit: 3)
    private let skipLock = NSLock()
    private var skipFilter = SkipFilter()
    private var task: Task<Void, Never>?

    private static let chunkSize = 16
    /// A single photo can never block the scan longer than this (stalled iCloud download, stuck Vision call).
    private static let perPhotoTimeout: Double = 60

    init(cache: FeatureCache, history: ReviewHistoryStore, config: TuningConfig, reasoner: Reasoner,
         embedder: ImageEmbedder = VisionFeaturePrintEmbedder()) {
        self.cache = cache
        self.history = history
        self.config = config
        self.reasoner = reasoner
        self.embedder = embedder
    }

    func events(since start: Date?) -> AsyncStream<PipelineEvent> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) { [self] in
                await self.run(since: start, continuation: continuation)
                continuation.finish()
            }
            self.task = task
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The user finished with one yielded batch; lets the pipeline work further ahead.
    func batchConsumed() {
        Task { await limiter.release() }
    }

    /// Adds session decisions (skipped or kept photos) to the running snapshot (§7.9).
    func noteReviewed(_ ids: [String]) {
        skipLock.withLock { skipFilter.insert(ids) }
    }

    func cancel() {
        task?.cancel()
        Task { await limiter.cancel() }
    }

    // MARK: - Run

    private func run(since start: Date?, continuation: AsyncStream<PipelineEvent>.Continuation) async {
        reasoner.prewarm()
        let snapshot = await history.reviewedAssetIDs()
        skipLock.withLock { skipFilter = SkipFilter(skippedIDs: snapshot) }

        let result = PhotoLibraryService.fetchAssets(since: start)
        var progress = ScanProgress(scanned: 0, total: result.count, hiddenSkipped: 0)
        continuation.yield(.progress(progress))

        var segmenter = BatchSegmenter<[Float]>(config: config, distance: EmbeddingMath.distance)
        var assetsByID: [String: PHAsset] = [:]
        var recentIDs: [String] = []   // the open batch is always within the last maxBatch photos
        var index = 0

        while index < result.count {
            if Task.isCancelled { return }
            let end = min(index + Self.chunkSize, result.count)
            let chunk = result.objects(at: IndexSet(integersIn: index..<end))
            index = end

            let embeddings = await embeddingsFor(chunk)
            for asset in chunk {
                if Task.isCancelled { return }
                assetsByID[asset.localIdentifier] = asset
                recentIDs.append(asset.localIdentifier)
                if recentIDs.count > config.maxBatch { recentIDs.removeFirst(recentIDs.count - config.maxBatch) }
                let entry = BatchSegmenter<[Float]>.Entry(photo: PhotoLibraryService.photoItem(for: asset),
                                                          embedding: embeddings[asset.localIdentifier])
                progress.scanned += 1
                if let closed = segmenter.add(entry) {
                    guard await handle(closed, assets: assetsByID, progress: &progress, continuation: continuation) else { return }
                }
            }
            continuation.yield(.progress(progress))
            // Keep memory bounded: only assets of the open batch can still be needed.
            if assetsByID.count > config.maxBatch * 4 {
                let keep = Set(recentIDs)
                assetsByID = assetsByID.filter { keep.contains($0.key) }
            }
        }
        if let closed = segmenter.finish() {
            guard await handle(closed, assets: assetsByID, progress: &progress, continuation: continuation) else { return }
        }
        continuation.yield(.finished(progress))
    }

    /// Returns false when the scan was cancelled.
    private func handle(_ entries: [BatchSegmenter<[Float]>.Entry], assets: [String: PHAsset],
                        progress: inout ScanProgress,
                        continuation: AsyncStream<PipelineEvent>.Continuation) async -> Bool {
        let ids = entries.map(\.photo.id)
        if skipLock.withLock({ skipFilter.shouldHide(ids) }) {
            progress.hiddenSkipped += 1
            continuation.yield(.progress(progress))
            return true
        }
        guard let batch = await analyze(entries.map(\.photo), assets: assets) else {
            print("Batch auto-skipped: analysis failed for \(ids)")
            return !Task.isCancelled
        }
        if Task.isCancelled { return false }
        guard await limiter.acquire() else { return false }
        continuation.yield(.batch(batch, progress))
        return !Task.isCancelled
    }

    // MARK: - Embeddings

    private func embeddingsFor(_ chunk: [PHAsset]) async -> [String: [Float]] {
        let ids = chunk.map(\.localIdentifier)
        let cached = await cache.entries(for: ids)
        var out: [String: [Float]] = [:]
        var todo: [PHAsset] = []
        for asset in chunk {
            let modified = asset.modificationDate ?? .distantPast
            if let hit = cached[asset.localIdentifier], abs(hit.modificationDate.timeIntervalSince(modified)) < 1 {
                out[asset.localIdentifier] = EmbeddingMath.decode(hit.embedding)
            } else {
                todo.append(asset)
            }
        }
        guard !todo.isEmpty else { return out }

        let computed = await parallelMap(todo) { [embedder] asset -> (String, Date, [Float])? in
            do {
                let v = try await withTimeout(seconds: Self.perPhotoTimeout) { try await embedder.embedding(for: asset) }
                return (asset.localIdentifier, asset.modificationDate ?? .distantPast, v)
            } catch {
                print("Embedding failed for \(asset.localIdentifier): \(error)")
                return nil
            }
        }
        var toStore: [(assetID: String, modificationDate: Date, embedding: Data)] = []
        for case let (id, date, v)? in computed {
            out[id] = v
            toStore.append((id, date, EmbeddingMath.encode(v)))
        }
        await cache.storeEmbeddings(toStore)
        return out
    }

    // MARK: - Analysis

    private func analyze(_ photos: [PhotoItem], assets: [String: PHAsset]) async -> AnalyzedBatch? {
        let cached = await cache.entries(for: photos.map(\.id))
        var signals: [String: QualitySignals] = [:]
        var todo: [PHAsset] = []
        for photo in photos {
            if let q = cached[photo.id]?.quality {
                signals[photo.id] = q
            } else if let asset = assets[photo.id] {
                todo.append(asset)
            }
        }
        let computed = await parallelMap(todo) { asset -> (String, QualitySignals)? in
            do {
                let q = try await withTimeout(seconds: Self.perPhotoTimeout) { try await QualityAnalyzer.analyze(asset) }
                return (asset.localIdentifier, q)
            } catch {
                print("Quality analysis failed for \(asset.localIdentifier): \(error)")
                return nil
            }
        }
        for case let (id, q)? in computed {
            signals[id] = q
            await cache.storeQuality(id, q)
        }

        let usable = photos.filter { signals[$0.id] != nil }
        guard usable.count >= config.minBatch,
              let ranking = BestPhotoRanker.rank(photos: usable, signals: signals, config: config) else { return nil }
        let bestIndex = (usable.firstIndex { $0.id == ranking.bestID } ?? 0) + 1
        let reason = await reasoner.reason(facts: ranking.facts, bestIndex: bestIndex, photoCount: usable.count,
                                           scene: ranking.sceneType)
        return AnalyzedBatch(photos: usable, signals: signals, scores: ranking.scores, bestID: ranking.bestID,
                             runnerUpID: ranking.runnerUpID, confidence: ranking.confidence, reason: reason,
                             reasonFacts: ranking.facts, sceneType: ranking.sceneType, breakdowns: ranking.breakdowns)
    }

    // MARK: - Concurrency

    private var maxParallel: Int {
        ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? 1 : 4
    }

    /// Ordered async map with bounded parallelism (§7.4 step 6).
    private func parallelMap<T, R: Sendable>(_ items: [T], _ transform: @escaping @Sendable (T) async -> R) async -> [R] {
        let limit = maxParallel
        return await withTaskGroup(of: (Int, R).self) { group in
            var results = [R?](repeating: nil, count: items.count)
            var next = 0
            for _ in 0..<min(limit, items.count) {
                let i = next
                group.addTask { (i, await transform(items[i])) }
                next += 1
            }
            for await (i, r) in group {
                results[i] = r
                if next < items.count && !Task.isCancelled {
                    let j = next
                    group.addTask { (j, await transform(items[j])) }
                    next += 1
                }
            }
            return results.compactMap { $0 }
        }
    }
}
