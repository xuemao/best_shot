import SwiftUI
import BestShotCore

/// Skip / Delete all / Confirm buttons with the favorite and can't-delete notes (§4.2, §5).
struct ActionBar: View {
    let batch: AnalyzedBatch
    let selection: KeepSelection
    let isWorking: Bool
    let onSkip: () -> Void
    let onDeleteAll: () -> Void
    let onConfirm: () -> Void

    private var anyDeletable: Bool { batch.photos.contains(where: \.canDelete) }

    private var notKept: [PhotoItem] { batch.photos.filter { !selection.isKept($0.id) } }
    private var deletable: [PhotoItem] { selection.toDelete(in: batch.photos) }
    private var undeletableCount: Int { notKept.count - deletable.count }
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
            HStack(spacing: 8) {
                Button(action: onSkip) {
                    Text("Skip")
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 64)
                        .frame(height: 44)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive, action: onDeleteAll) {
                    Text("Delete all")
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 88)
                        .frame(height: 44)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(!anyDeletable)

                Button(action: onConfirm) {
                    Text(selection.confirmLabel(in: batch.photos))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!selection.canConfirm(in: batch.photos))
            }
            .font(.body.weight(.semibold))
            .disabled(isWorking)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
