import SwiftUI

struct DoneSummaryView: View {
    let summary: ReviewViewModel.Summary
    let start: Date?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if summary.reviewed == 0 {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 56))
                    .foregroundStyle(.green)
                Text(start.map { "No new similar photo groups since \($0.formatted(date: .abbreviated, time: .omitted))." }
                     ?? "No new similar photo groups found.")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if summary.hiddenSkipped > 0 {
                    Text("(\(summary.hiddenSkipped) previously reviewed \(summary.hiddenSkipped == 1 ? "batch" : "batches") hidden; you can reset this in Me)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            } else {
                Text("🎉").font(.system(size: 64))
                Text("All done!").font(.title.bold())
                VStack(spacing: 4) {
                    Text("Reviewed \(summary.reviewed) \(summary.reviewed == 1 ? "batch" : "batches")")
                    Text("Deleted \(summary.deleted) \(summary.deleted == 1 ? "photo" : "photos")")
                    if summary.bytesFreed > 0 { Text("~\(Format.bytes(summary.bytesFreed)) freed") }
                    if summary.hiddenSkipped > 0 {
                        Text("\(summary.hiddenSkipped) previously reviewed \(summary.hiddenSkipped == 1 ? "batch" : "batches") hidden")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.body)
            }
            Button("Back to Home") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 12)
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
