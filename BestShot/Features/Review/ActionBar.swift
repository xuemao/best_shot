import SwiftUI
import BestShotCore

/// Skip / Confirm buttons with the favorite and can't-delete notes (§4.2, §5).
struct ActionBar: View {
    let batch: AnalyzedBatch
    let currentBestID: String
    let isWorking: Bool
    let onSkip: () -> Void
    let onConfirm: () -> Void

    private var others: [PhotoItem] { batch.photos.filter { $0.id != currentBestID } }
    private var deletable: [PhotoItem] { others.filter(\.canDelete) }
    private var undeletableCount: Int { others.count - deletable.count }
    private var favoritesToDelete: [Int] {
        deletable.filter(\.isFavorite).compactMap { batch.displayIndex(of: $0.id) }
    }

    var body: some View {
        VStack(spacing: 6) {
            if !favoritesToDelete.isEmpty {
                Label("\(TemplateReasoner.photos(favoritesToDelete).capitalizedFirst) \(favoritesToDelete.count == 1 ? "is a Favorite" : "are Favorites") and will be deleted",
                      systemImage: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.pink)
            }
            if undeletableCount > 0 {
                Text("\(undeletableCount) \(undeletableCount == 1 ? "photo" : "photos") can't be deleted (synced from computer)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Button(action: onSkip) {
                    Text("Skip")
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 88)
                        .frame(height: 44)
                }
                .buttonStyle(.bordered)

                Button(action: onConfirm) {
                    Text(confirmLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.body.weight(.semibold))
            .disabled(isWorking)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var confirmLabel: String {
        let keep = batch.displayIndex(of: currentBestID) ?? 1
        return deletable.isEmpty ? "Keep #\(keep)" : "Keep #\(keep), delete \(deletable.count)"
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
