import SwiftUI
import BestShotCore

/// Fixed-height horizontal strip of thumbnails with 1-based indexes (§4.2).
struct ThumbnailStrip: View {
    let batch: AnalyzedBatch
    let currentBestID: String
    let onTap: (Int) -> Void
    let onSetBest: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(batch.photos.enumerated()), id: \.element.id) { index, photo in
                        VStack(spacing: 4) {
                            PhotoImageView(assetID: photo.id, targetSize: ImageLoader.Size.thumbnail, contentMode: .fill)
                                .frame(width: 80, height: 80)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color.accentColor, lineWidth: photo.id == currentBestID ? 3 : 0)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if photo.id == currentBestID {
                                        Image(systemName: "star.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.yellow)
                                            .padding(4)
                                            .background(.black.opacity(0.5), in: Circle())
                                            .padding(3)
                                    }
                                }
                                .overlay(alignment: .bottomLeading) {
                                    if photo.isFavorite {
                                        Image(systemName: "heart.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.white)
                                            .padding(4)
                                    }
                                }
                            Text("\(index + 1)")
                                .font(.caption)
                                .foregroundStyle(photo.id == currentBestID ? Color.accentColor : .secondary)
                        }
                        .id(photo.id)
                        .contentShape(Rectangle())
                        .onTapGesture { onTap(index) }
                        .contextMenu {
                            Button { onSetBest(photo.id) } label: { Label("Set as best", systemImage: "star") }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .frame(height: 110)
            .onAppear { proxy.scrollTo(currentBestID, anchor: .center) }
            .onChange(of: currentBestID) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}
