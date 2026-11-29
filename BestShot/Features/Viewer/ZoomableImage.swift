import SwiftUI

/// Full-resolution photo with pinch and double-tap zoom. Shows the screen-size image while the
/// full-size one loads (possibly from iCloud).
struct ZoomableImage: View {
    let assetID: String
    @Binding var isZoomed: Bool

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            PhotoImageView(assetID: assetID,
                           targetSize: CGSize(width: geo.size.width * displayScale * 2,
                                              height: geo.size.height * displayScale * 2))
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .gesture(magnify)
                .simultaneousGesture(scale > 1 ? pan : nil)
                .onTapGesture(count: 2) {
                    withAnimation(.spring) {
                        if scale > 1 { reset() } else { scale = 2.5; lastScale = 2.5; isZoomed = true }
                    }
                }
        }
        .clipped()
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(6, max(1, lastScale * value.magnification))
                isZoomed = scale > 1
            }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 { withAnimation(.spring) { reset() } }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func reset() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
        isZoomed = false
    }
}
