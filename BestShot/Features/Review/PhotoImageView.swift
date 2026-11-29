import SwiftUI
import Photos

/// Loads and shows one PHAsset image at a given size. Cancels its request when it disappears.
struct PhotoImageView: View {
    let assetID: String
    var targetSize: CGSize
    var contentMode: ContentMode = .fit

    @State private var image: UIImage?
    @State private var downloadProgress: Double?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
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
        .task(id: "\(assetID)-\(Int(targetSize.width))") {
            await load()
        }
    }

    private func load() async {
        guard let asset = PhotoLibraryService.assets(for: [assetID]).first else { return }
        let stream = AsyncStream<UIImage> { continuation in
            let requestID = ImageLoader.shared.image(
                for: asset, targetSize: targetSize,
                contentMode: contentMode == .fill ? .aspectFill : .aspectFit,
                onUpdate: { img, isFinal in
                    continuation.yield(img)
                    if isFinal { continuation.finish() }
                },
                onProgress: { p in downloadProgress = p })
            continuation.onTermination = { _ in ImageLoader.shared.cancel(requestID) }
        }
        for await img in stream {
            image = img
        }
        downloadProgress = nil
    }
}
