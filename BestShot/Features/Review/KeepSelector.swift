import SwiftUI

/// Photos-app style selection circle (D11): empty = will be deleted, filled tick = will be kept.
/// Used on the main pager photo, the full-screen viewer and (small, non-interactive) thumbnails.
struct KeepSelector: View {
    let isKept: Bool
    var size: CGFloat = 34
    var action: (() -> Void)?

    var body: some View {
        let circle = ZStack {
            Circle()
                .fill(isKept ? Color.accentColor : Color.black.opacity(0.25))
            Circle()
                .strokeBorder(.white, lineWidth: max(1.5, size / 14))
            if isKept {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)

        if let action {
            Button(action: action) {
                circle
                    .padding(10)            // 54pt+ hit target for the default size
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isKept ? "Keeping this photo" : "Not keeping this photo")
            .accessibilityHint("Double-tap to toggle")
            .accessibilityAddTraits(isKept ? .isSelected : [])
        } else {
            circle.accessibilityHidden(true)
        }
    }
}
