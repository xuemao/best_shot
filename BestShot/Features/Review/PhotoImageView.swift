import SwiftUI
import Photos

/// Loads and shows one PHAsset image at a given size. Never spins forever: on failure or timeout it
/// falls back to a smaller local version, and if that fails too it shows a tap-to-retry placeholder.
struct PhotoImageView: View {
    let assetID: String
    var targetSize: CGSize
    var contentMode: ContentMode = .fit

    @State private var image: UIImage?
    @State private var downloadProgress: Double?
    @State private var failed = false
    @State private var attempt = 0

    private static let timeout: Duration = .seconds(45)

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Rectangle().fill(.quaternary)
                    .overlay {
                        VStack(spacing: 4) {
                            Image(systemName: "exclamationmark.icloud")
                            Text("Tap to retry").font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { attempt += 1 }
            } else {
                Rectangle().fill(.quaternary)
                    .overlay { ProgressView() }
            }
            if let downloadProgress, downloadProgress < 1 {
                Label("\(Int(downloadProgress * 100))%", systemImage: "icloud.and.arrow.down")
                    .font(.caption2)
                    .padding(6)
                    .background(.thinMaterial, in: Capsule())
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .task(id: "\(assetID)-\(Int(targetSize.width))-\(attempt)") {
            await load()
        }
    }

    private func load() async {
        failed = false
        guard let asset = PhotoLibraryService.assets(for: [assetID]).first else {
            print("PhotoImageView: asset not found (deleted or not accessible): \(assetID)")
            failed = true
            return
        }
        let gotFinal = await request(asset, size: targetSize, network: true)
        if Task.isCancelled { return }
        downloadProgress = nil
        if gotFinal { return }
        // Full-size failed or timed out (usually an iCloud download). Try a small local version.
        if image == nil {
            _ = await request(asset, size: ImageLoader.Size.thumbnail, network: false)
            if Task.isCancelled { return }
        }
        failed = image == nil
    }

    /// Returns true when the final (non-degraded) image arrived. Degraded previews are shown as they come.
    private func request(_ asset: PHAsset, size: CGSize, network: Bool) async -> Bool {
        let stream = AsyncStream<ImageLoader.DisplayResult> { continuation in
            let requestID = ImageLoader.shared.image(
                for: asset, targetSize: size,
                contentMode: contentMode == .fill ? .aspectFill : .aspectFit,
                networkAccessAllowed: network,
                onResult: { result in
                    continuation.yield(result)
                    if result.isFinal { continuation.finish() }
                },
                onProgress: network ? { p in downloadProgress = p } : nil)
            continuation.onTermination = { _ in ImageLoader.shared.cancel(requestID) }
        }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                for await result in stream {
                    if let img = result.image { image = img }
                    if result.isFinal {
                        if let error = result.error {
                            print("PhotoImageView: load failed for \(asset.localIdentifier) (network: \(network)): \(error)")
                        }
                        return result.image != nil
                    }
                }
                return false
            }
            group.addTask {
                // Cancelled (and returns immediately) as soon as the load finishes first.
                guard (try? await Task.sleep(for: Self.timeout)) != nil else { return false }
                print("PhotoImageView: timed out loading \(asset.localIdentifier) (network: \(network))")
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
