import SwiftUI
import BestShotCore

/// Main review area (§4.2, D11): swipe left/right through every photo in the batch. Each photo has a
/// keep selector in its top-right corner; the AI pick starts selected. Tap the photo for full screen.
struct ReviewPager: View {
    let batch: AnalyzedBatch
    let selection: KeepSelection
    let dryRun: Bool
    @Binding var pageIndex: Int
    let onToggleKeep: (String) -> Void
    let onOpenViewer: (Int) -> Void

    @Environment(\.displayScale) private var displayScale

    private var currentPhoto: PhotoItem { batch.photos[min(max(pageIndex, 0), batch.photos.count - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                TabView(selection: $pageIndex) {
                    ForEach(Array(batch.photos.enumerated()), id: \.element.id) { index, photo in
                        page(photo, index: index, size: geo.size)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .frame(maxHeight: .infinity)

            caption
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
        }
        .padding(.vertical, 12)
    }

    private func page(_ photo: PhotoItem, index: Int, size: CGSize) -> some View {
        let w = max(size.width - 24, 1), h = max(size.height, 1)
        return PhotoImageView(assetID: photo.id,
                              targetSize: CGSize(width: w * displayScale, height: h * displayScale))
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture { onOpenViewer(index) }
            .overlay(alignment: .topTrailing) {
                KeepSelector(isKept: selection.isKept(photo.id)) { onToggleKeep(photo.id) }
            }
            .overlay(alignment: .topLeading) { badges(photo, index: index) }
            .frame(width: size.width, height: size.height)
    }

    private func badges(_ photo: PhotoItem, index: Int) -> some View {
        HStack(spacing: 6) {
            Text("\(index + 1) / \(batch.photos.count)")
                .monospacedDigit()
            if photo.id == batch.bestID {
                Label("AI pick", systemImage: "sparkles")
            }
            if photo.isFavorite {
                Image(systemName: "heart.fill")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.black.opacity(0.45), in: Capsule())
        .padding(12)
    }

    @ViewBuilder
    private var caption: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let ai = batch.displayIndex(of: batch.bestID) {
                Label("AI pick: Photo \(ai)", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
            }
            Text(batch.reason)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            if batch.burstFrameCount > 0 {
                Label("Includes \(batch.burstFrameCount) burst frames. Most are hidden in the Photos grid (open the burst and tap Select… to see them) but still use storage.",
                      systemImage: "square.stack.3d.down.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            if let other = batch.closeCallWith, let ai = batch.displayIndex(of: batch.bestID) {
                Label("Close call: photos \(min(ai, other)) and \(max(ai, other)) are very similar",
                      systemImage: "equal.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if dryRun {
                Label("Dry run: nothing will actually be deleted", systemImage: "testtube.2")
                    .font(.caption2)
                    .foregroundStyle(.blue)
            }
        }
    }
}
