import SwiftUI
import BestShotCore

/// Fixed-height strip of thumbnails with 1-based indexes (§4.2). Shows which photos are kept and which
/// one is on screen in the pager; tapping a thumbnail jumps the pager there.
struct ThumbnailStrip: View {
    let batch: AnalyzedBatch
    let selection: KeepSelection
    let pageIndex: Int
    let onSelectPage: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(batch.photos.enumerated()), id: \.element.id) { index, photo in
                        thumbnail(photo, index: index)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelectPage(index) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .frame(height: 110)
            .onAppear { proxy.scrollTo(pageIndex, anchor: .center) }
            .onChange(of: pageIndex) { _, index in
                withAnimation { proxy.scrollTo(index, anchor: .center) }
            }
        }
    }

    private func thumbnail(_ photo: PhotoItem, index: Int) -> some View {
        let kept = selection.isKept(photo.id)
        let onScreen = index == pageIndex
        return VStack(spacing: 4) {
            PhotoImageView(assetID: photo.id, targetSize: ImageLoader.Size.thumbnail, contentMode: .fill)
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .opacity(kept ? 1 : 0.6)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.primary, lineWidth: onScreen ? 3 : 0)
                }
                .overlay(alignment: .bottomTrailing) {
                    KeepSelector(isKept: kept, size: 20).padding(4)
                }
                .overlay(alignment: .topLeading) {
                    if photo.id == batch.bestID {
                        Image(systemName: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                            .padding(4)
                            .background(.black.opacity(0.5), in: Circle())
                            .padding(3)
                    }
                }
            Text("\(index + 1)")
                .font(.caption.weight(onScreen ? .bold : .regular))
                .foregroundStyle(onScreen ? Color.primary : .secondary)
        }
    }
}
