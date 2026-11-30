import SwiftUI
import UIKit
import BestShotCore

/// The review session (scan pipeline) is owned by HomeView and lives until the user navigates back,
/// so switching tabs or opening the viewer doesn't stop the scan.
struct ReviewFlowView: View {
    let start: Date?
    let model: ReviewViewModel

    @Environment(AppEnvironment.self) private var env
    @State private var showViewer = false

    var body: some View {
        content(model)
            .toast(Binding(get: { model.toast }, set: { model.toast = $0 }))
            .navigationBarTitleDisplayMode(.inline)
            // Left/right swipes page through photos; leaving the review needs the Back button (D11).
            .background(BackSwipeDisabler())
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
        .fullScreenCover(isPresented: $showViewer) {
            if let batch = model.currentBatch {
                PhotoViewer(batch: batch, model: model, showInfo: env.settings.showInfoPanel)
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
                Text("Batch \(model.batchNumber) · \(batch.photos.count) photos"
                     + (batch.burstFrameCount > 0 ? " · burst" : "")
                     + (model.scanFinished ? "" : " · scanning…"))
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
        let page = Binding(get: { model.pageIndex }, set: { model.pageIndex = $0 })
        ThumbnailStrip(batch: batch, selection: selection, pageIndex: model.pageIndex,
                       onSelectPage: { index in withAnimation { model.pageIndex = index } })
        Divider()
        ReviewPager(batch: batch, selection: selection, dryRun: model.dryRun, pageIndex: page,
                    onToggleKeep: { model.toggleKeep($0) },
                    onOpenViewer: { index in
                        model.pageIndex = index
                        showViewer = true
                    })
            .id(batch.id)
        Divider()
        ActionBar(batch: batch, selection: selection, isWorking: model.isWorking,
                  onSkip: { Task { await model.skip() } },
                  onDeleteAll: { Task { await model.deleteAll() } },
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

/// Turns off the navigation back-swipe while the review screen is visible (D11), restoring it after.
/// iOS 26 has two: the edge swipe and the full-screen content swipe.
private struct BackSwipeDisabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private weak var nav: UINavigationController?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            nav = navigationController ?? parent?.navigationController
            setEnabled(false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setEnabled(true)
        }

        private func setEnabled(_ enabled: Bool) {
            nav?.interactivePopGestureRecognizer?.isEnabled = enabled
            nav?.interactiveContentPopGestureRecognizer?.isEnabled = enabled
        }
    }
}
