import SwiftUI
import Photos
import BestShotCore

/// Calibration tool (§9.3): look at consecutive photo pairs, tag same/different, pick T by best F1.
struct CalibrationView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(SettingsStore.self) private var settings

    struct Pair: Identifiable {
        let id: String
        let a: String
        let b: String
        let gap: Double
        let distance: Double
        var tag: Bool?
    }

    @State private var pairs: [Pair] = []
    @State private var loading = false
    @State private var status = ""

    private var samples: [Calibration.Sample] {
        pairs.compactMap { p in p.tag.map { Calibration.Sample(distance: p.distance, gapSeconds: p.gap, same: $0) } }
    }

    var body: some View {
        List {
            Section {
                Text("Loads the 200 most recent photos and shows consecutive pairs taken within 2 minutes. Tag each pair, then apply the suggested threshold.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(loading ? "Loading…" : "Load recent pairs") { Task { await load() } }
                    .disabled(loading)
                if !status.isEmpty { Text(status).font(.footnote) }
                LabeledContent("Current T", value: String(format: "%.3f", settings.config.simThreshold))
                if let best = Calibration.bestThreshold(samples) {
                    LabeledContent("Suggested T", value: String(format: "%.3f (F1 %.2f)", best.threshold, best.f1))
                    Button("Apply suggested threshold") { settings.config.simThreshold = best.threshold }
                }
                if !samples.isEmpty {
                    ShareLink(item: Calibration.csv(samples), preview: SharePreview("calibration.csv")) {
                        Label("Export CSV (\(samples.count) tagged)", systemImage: "square.and.arrow.up")
                    }
                }
            }
            ForEach($pairs) { $pair in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        PhotoImageView(assetID: pair.a, targetSize: ImageLoader.Size.thumbnail, contentMode: .fill)
                            .frame(width: 120, height: 120).clipped()
                        PhotoImageView(assetID: pair.b, targetSize: ImageLoader.Size.thumbnail, contentMode: .fill)
                            .frame(width: 120, height: 120).clipped()
                    }
                    Text(String(format: "distance %.3f · gap %.0fs · %@", pair.distance, pair.gap,
                                pair.distance <= settings.config.simThreshold ? "grouped now" : "split now"))
                        .font(.caption.monospaced())
                    Picker("Tag", selection: $pair.tag) {
                        Text("–").tag(Bool?.none)
                        Text("Same scene").tag(Bool?.some(true))
                        Text("Different").tag(Bool?.some(false))
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle("Calibration")
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let cache = env.cache
        let found: [Pair] = await Task.detached {
            let opts = PHFetchOptions()
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            opts.fetchLimit = 200
            let result = PHAsset.fetchAssets(with: opts)
            var assets: [PHAsset] = []
            result.enumerateObjects { a, _, _ in assets.append(a) }
            assets.reverse()
            let cached = await cache.entries(for: assets.map(\.localIdentifier))
            let embedder = VisionFeaturePrintEmbedder()
            var embeddings: [String: [Float]] = [:]
            for asset in assets {
                if let hit = cached[asset.localIdentifier] {
                    embeddings[asset.localIdentifier] = EmbeddingMath.decode(hit.embedding)
                } else if let v = try? await embedder.embedding(for: asset) {
                    embeddings[asset.localIdentifier] = v
                }
            }
            var out: [Pair] = []
            for (a, b) in zip(assets, assets.dropFirst()) {
                guard let da = a.creationDate, let db = b.creationDate else { continue }
                let gap = db.timeIntervalSince(da)
                guard gap <= 120, let ea = embeddings[a.localIdentifier], let eb = embeddings[b.localIdentifier],
                      let d = EmbeddingMath.distance(ea, eb) else { continue }
                out.append(Pair(id: a.localIdentifier + b.localIdentifier, a: a.localIdentifier, b: b.localIdentifier,
                                gap: gap, distance: d))
            }
            return out
        }.value
        pairs = found
        status = "\(found.count) pairs found"
    }
}
