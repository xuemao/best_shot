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
    /// Gives up after `timeout`; the PhotoKit request is cancelled when the stream terminates.
    private func request(_ asset: PHAsset, size: CGSize, network: Bool) async -> Bool {
        let stream = displayStream(asset, size: size, network: network)
        let timeoutTask = Task { [stream] in
            guard (try? await Task.sleep(for: Self.timeout)) != nil else { return }
            stream.timeOut()
        }
        defer { timeoutTask.cancel() }

        for await event in stream.events {
            switch event {
            case .image(let img, let isFinal):
                image = img
                if isFinal { return true }
            case .failed(let error):
                print("PhotoImageView: load failed for \(asset.localIdentifier) (network: \(network)): \(error)")
                return false
            case .timedOut:
                print("PhotoImageView: timed out loading \(asset.localIdentifier) (network: \(network))")
                return false
            }
        }
        return false
    }

    private func displayStream(_ asset: PHAsset, size: CGSize, network: Bool) -> DisplayStream {
        let mode: PHImageContentMode = contentMode == .fill ? .aspectFill : .aspectFit
        let stream = DisplayStream()
        var progress: (@MainActor (Double) -> Void)? = nil
        if network {
            let progressBinding: Binding<Double?> = $downloadProgress
            progress = { (p: Double) in progressBinding.wrappedValue = p }
        }
        let onResult: @MainActor (ImageLoader.DisplayResult) -> Void = { (result: ImageLoader.DisplayResult) in
            stream.deliver(result)
        }
        let requestID = ImageLoader.shared.image(for: asset, targetSize: size, contentMode: mode,
                                                 networkAccessAllowed: network,
                                                 onResult: onResult,
                                                 onProgress: progress)
        stream.onCancel { ImageLoader.shared.cancel(requestID) }
        return stream
    }
}

/// Bridges PhotoKit display callbacks into an AsyncStream that always ends
/// (final image, error, or timeout).
private final class DisplayStream: @unchecked Sendable {
    enum Event {
        case image(UIImage, isFinal: Bool)
        case failed(Error)
        case timedOut
    }

    let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation

    init() {
        let (stream, continuation) = AsyncStream<Event>.makeStream()
        events = stream
        self.continuation = continuation
    }

    func onCancel(_ cancel: @escaping @Sendable () -> Void) {
        continuation.onTermination = { _ in cancel() }
    }

    func deliver(_ result: ImageLoader.DisplayResult) {
        if let image = result.image {
            continuation.yield(.image(image, isFinal: result.isFinal))
            if result.isFinal { continuation.finish() }
        } else {
            continuation.yield(.failed(result.error ?? ImageLoader.LoadError.noImage))
            continuation.finish()
        }
    }

    func timeOut() {
        continuation.yield(.timedOut)
        continuation.finish()
    }
}
