import SwiftUI
import Photos
import BestShotCore

/// Full-screen viewer: swipe between photos, pinch/double-tap zoom, swipe down to close (§4.3).
/// Shares the page index and keep selection with the main review screen (D11).
struct PhotoViewer: View {
    let batch: AnalyzedBatch
    let model: ReviewViewModel
    let showInfo: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var dragOffset: CGFloat = 0
    @State private var zoomed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .opacity(1 - min(0.6, abs(dragOffset) / 600))

            TabView(selection: Binding(get: { model.pageIndex }, set: { model.pageIndex = $0 })) {
                ForEach(Array(batch.photos.enumerated()), id: \.element.id) { i, photo in
                    ZoomableImage(assetID: photo.id, isZoomed: i == model.pageIndex ? $zoomed : .constant(false))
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
    }

    private var index: Int { min(max(model.pageIndex, 0), batch.photos.count - 1) }
    private var currentPhoto: PhotoItem { batch.photos[index] }
    private var isKept: Bool { model.selection?.isKept(currentPhoto.id) ?? false }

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
            if currentPhoto.id == batch.bestID {
                Label("AI pick", systemImage: "sparkles").font(.subheadline).foregroundStyle(.yellow)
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

    /// Only control: the keep selector in the bottom-right corner (D11).
    private var bottomBar: some View {
        HStack {
            Spacer()
            KeepSelector(isKept: isKept, size: 40) { model.toggleKeep(currentPhoto.id) }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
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
