import SwiftUI
import BestShotCore

/// Fixed-height horizontal strip of thumbnails with 1-based indexes (§4.2).
struct ThumbnailStrip: View {
    let batch: AnalyzedBatch
    let selection: KeepSelection
    let onTap: (Int) -> Void
    let onSetBest: (String) -> Void
    let onToggleKeep: (String) -> Void

    private var currentBestID: String { selection.bestID }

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
                                        .strokeBorder(photo.id == currentBestID ? Color.accentColor : Color.green,
                                                      lineWidth: selection.isKept(photo.id) ? 3 : 0)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if selection.isExtraKeep(photo.id) {
                                        Image(systemName: "checkmark")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                            .padding(4)
                                            .background(Color.green, in: Circle())
                                            .padding(3)
                                    }
                                }
                                .opacity(selection.isKept(photo.id) ? 1 : 0.75)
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
                            Text(selection.isExtraKeep(photo.id) ? "\(index + 1) · keep" : "\(index + 1)")
                                .font(.caption)
                                .foregroundStyle(photo.id == currentBestID ? Color.accentColor
                                                 : selection.isExtraKeep(photo.id) ? Color.green : .secondary)
                        }
                        .id(photo.id)
                        .contentShape(Rectangle())
                        .onTapGesture { onTap(index) }
                        .contextMenu {
                            if photo.id != currentBestID {
                                Button { onSetBest(photo.id) } label: { Label("Set as best", systemImage: "star") }
                                Button { onToggleKeep(photo.id) } label: {
                                    selection.isExtraKeep(photo.id)
                                        ? Label("Don't keep", systemImage: "xmark.circle")
                                        : Label("Keep this too", systemImage: "checkmark.circle")
                                }
                            }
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
