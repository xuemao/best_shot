import SwiftUI
import Photos
import BestShotCore

/// Full-screen viewer: swipe between photos, pinch/double-tap zoom, swipe down to close (§4.3).
struct PhotoViewer: View {
    let batch: AnalyzedBatch
    let startIndex: Int
    /// Snapshot at presentation; updated locally so the buttons react immediately.
    @State var selection: KeepSelection
    let showInfo: Bool
    let onSetBest: (String) -> Void
    let onToggleKeep: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int = 0
    @State private var dragOffset: CGFloat = 0
    @State private var zoomed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .opacity(1 - min(0.6, abs(dragOffset) / 600))

            TabView(selection: $index) {
                ForEach(Array(batch.photos.enumerated()), id: \.element.id) { i, photo in
                    ZoomableImage(assetID: photo.id, isZoomed: i == index ? $zoomed : .constant(false))
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .offset(y: dragOffset)
            .simultaneousGesture(dismissDrag)

            VStack {
                topBar
                Spacer()
                if showInfo { infoPanel }
                bottomBar
            }
            .opacity(dragOffset == 0 ? 1 : 0)
        }
        .statusBarHidden()
        .onAppear {
            index = startIndex
        }
    }

    private var currentPhoto: PhotoItem { batch.photos[min(max(index, 0), batch.photos.count - 1)] }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !zoomed, value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                if dragOffset > 140 || value.predictedEndTranslation.height > 400 {
                    dismiss()
                } else {
                    withAnimation(.spring) { dragOffset = 0 }
                }
            }
    }

    private var topBar: some View {
        HStack {
            Text("\(index + 1) / \(batch.photos.count)")
                .font(.headline)
                .monospacedDigit()
            if currentPhoto.id == selection.bestID {
                Label("Best", systemImage: "star.fill").font(.subheadline).foregroundStyle(.yellow)
            } else if selection.isExtraKeep(currentPhoto.id) {
                Label("Keeping", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.green)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close")
        }
        .foregroundStyle(.white)
        .padding()
    }

    private var bottomBar: some View {
        let id = currentPhoto.id
        let isBest = id == selection.bestID
        let isExtra = selection.isExtraKeep(id)
        return HStack(spacing: 12) {
            Button {
                selection.toggleKeep(id)
                onToggleKeep(id)
            } label: {
                Label(isBest ? "Always kept" : isExtra ? "Keeping" : "Keep this too",
                      systemImage: isExtra || isBest ? "checkmark.circle.fill" : "circle")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.bordered)
            .tint(isExtra ? .green : .white)
            .disabled(isBest)

            Button {
                selection.setBest(id)
                onSetBest(id)
            } label: {
                Label(isBest ? "Current best" : "Set as best", systemImage: isBest ? "checkmark" : "star")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isBest)
        }
        .font(.headline)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var infoPanel: some View {
        if let s = batch.signals[currentPhoto.id] {
            let b = batch.breakdowns[currentPhoto.id]
            VStack(alignment: .leading, spacing: 2) {
                Text("Scene: \(batch.sceneType.displayName) · score \(String(format: "%.3f", batch.scores[currentPhoto.id] ?? 0))")
                if !s.faces.isEmpty, let b {
                    Text("Faces: \(b.peoplePresent) · eyes closed: \(b.closedEyePeople)")
                }
                Text(String(format: "Sharpness %.0f · Exposure %.2f · Aesthetics %.2f", s.globalSharpness, s.exposure, s.aesthetics))
                if let tilt = s.horizonTiltDeg { Text(String(format: "Horizon tilt %.1f°", tilt)) }
                if let b, b.penaltyMultiplier < 1 { Text(String(format: "Penalty ×%.2f", b.penaltyMultiplier)) }
                if !s.sceneLabels.isEmpty { Text("Labels: \(s.sceneLabels.prefix(4).joined(separator: ", "))") }
            }
            .font(.caption2.monospaced())
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
        }
    }
}
