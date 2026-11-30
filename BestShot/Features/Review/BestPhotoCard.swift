import SwiftUI
import BestShotCore

/// Large current-best photo plus the AI reason text (§4.2).
struct BestPhotoCard: View {
    let batch: AnalyzedBatch
    let selection: KeepSelection
    let dryRun: Bool
    let onTap: () -> Void

    @Environment(\.displayScale) private var displayScale

    private var currentBestID: String { selection.bestID }
    private var userPicked: Bool { selection.userOverrodeBest }
    private var extraKeeps: [Int] {
        batch.photos.enumerated().filter { selection.isExtraKeep($0.element.id) }.map { $0.offset + 1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                PhotoImageView(assetID: currentBestID,
                               targetSize: CGSize(width: geo.size.width * displayScale,
                                                  height: geo.size.height * displayScale))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTap)
                    .id(currentBestID)
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 4) {
                if userPicked, let mine = batch.displayIndex(of: currentBestID), let ai = batch.displayIndex(of: batch.bestID) {
                    Label("You picked photo \(mine) (AI suggested \(ai))", systemImage: "hand.tap")
                        .font(.subheadline.weight(.semibold))
                } else if let ai = batch.displayIndex(of: batch.bestID) {
                    Label("AI pick: Photo \(ai)", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                }
                if !userPicked {
                    Text(batch.reason)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if !userPicked, let other = batch.closeCallWith, let ai = batch.displayIndex(of: batch.bestID) {
                    Label("Close call: photos \(min(ai, other)) and \(max(ai, other)) are very similar",
                          systemImage: "equal.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if !extraKeeps.isEmpty {
                    Label("Also keeping \(TemplateReasoner.photos(extraKeeps))", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                if dryRun {
                    Label("Dry run: nothing will actually be deleted", systemImage: "testtube.2")
                        .font(.caption2)
                        .foregroundStyle(.blue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
    }
}
