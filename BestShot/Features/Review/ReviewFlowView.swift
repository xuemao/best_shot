import SwiftUI
import BestShotCore

struct ReviewFlowView: View {
    let start: Date?

    @Environment(AppEnvironment.self) private var env
    @State private var model: ReviewViewModel?
    @State private var viewer: ViewerTarget?

    struct ViewerTarget: Identifiable {
        let index: Int
        var id: Int { index }
    }

    var body: some View {
        Group {
            if let model {
                content(model)
                    .toast(Binding(get: { model.toast }, set: { model.toast = $0 }))
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if model == nil {
                let m = ReviewViewModel(env: env)
                model = m
                m.start(since: start)
            }
        }
        .onDisappear {
            // Presenting the full-screen viewer also triggers onDisappear; only stop when leaving the flow.
            if viewer == nil { model?.stop() }
        }
    }

    @ViewBuilder
    private func content(_ model: ReviewViewModel) -> some View {
        VStack(spacing: 0) {
            switch model.phase {
            case .scanning(let p):
                StatusView(title: "Looking for similar photos…", progress: p)
            case .waitingForMore(let p):
                StatusView(title: "Finding the next batch…", progress: p)
            case .reviewing(let batch):
                reviewing(batch, model: model)
            case .done(let summary):
                DoneSummaryView(summary: summary, start: start)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { titleView(model) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil },
                                                            set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .fullScreenCover(item: $viewer) { target in
            if let batch = model.currentBatch, let selection = model.selection {
                PhotoViewer(batch: batch, startIndex: target.index, selection: selection,
                            showInfo: env.settings.showInfoPanel,
                            onSetBest: { model.setBest($0) }, onToggleKeep: { model.toggleKeep($0) })
            }
        }
    }

    @ViewBuilder
    private func titleView(_ model: ReviewViewModel) -> some View {
        if let batch = model.currentBatch, let first = batch.photos.first {
            VStack(spacing: 0) {
                Text(first.creationDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                    .font(.subheadline.weight(.semibold))
                Text(first.creationDate.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                Text(model.scanFinished ? "Batch \(model.batchNumber) · \(batch.photos.count) photos"
                     : "Batch \(model.batchNumber) · \(batch.photos.count) photos · scanning…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Best Shot").font(.headline)
        }
    }

    @ViewBuilder
    private func reviewing(_ batch: AnalyzedBatch, model: ReviewViewModel) -> some View {
        let selection = model.selection ?? KeepSelection(aiBestID: batch.bestID)
        let bestID = selection.bestID
        ThumbnailStrip(batch: batch, selection: selection,
                       onTap: { viewer = ViewerTarget(index: $0) },
                       onSetBest: { model.setBest($0) },
                       onToggleKeep: { model.toggleKeep($0) })
        Divider()
        BestPhotoCard(batch: batch, selection: selection, dryRun: model.dryRun) {
            if let i = batch.photos.firstIndex(where: { $0.id == bestID }) { viewer = ViewerTarget(index: i) }
        }
        Divider()
        ActionBar(batch: batch, selection: selection, isWorking: model.isWorking,
                  onSkip: { Task { await model.skip() } },
                  onConfirm: { Task { await model.confirm() } })
    }
}

private struct StatusView: View {
    let title: String
    let progress: ScanProgress

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text(title).font(.headline)
            if progress.total > 0 {
                Text("Scanned \(progress.scanned.formatted()) of \(progress.total.formatted())")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                ProgressView(value: Double(progress.scanned), total: Double(max(progress.total, 1)))
                    .padding(.horizontal, 60)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
