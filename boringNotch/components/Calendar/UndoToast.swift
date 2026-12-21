//
//  UndoToast.swift
//  boringNotch
//

import SwiftUI

/// Says what the last change saved, with Undo beside it, like Google
/// Calendar's. Undo takes changes back one at a time, newest first; the
/// x keeps everything as it is.
struct UndoToast: View {
    let message: String
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Button(action: onUndo) {
                Text("Undo")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.effectiveAccent)
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.gray)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
            .help("Dismiss")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 22)
        .background(
            Capsule()
                .fill(Color(white: 0.14))
                .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
        )
    }
}

extension View {
    /// Inside the bottom corner of a tall calendar, or hung just under the strip.
    func undoToastPlacement(isInside: Bool, edge: Edge.Set) -> some View {
        alignmentGuide(.bottom) { isInside ? $0[.bottom] + 12 : $0[.top] - 4 }
            .padding(edge, 10)
    }
}

/// The calendar area the toast is placed against.
struct UndoToastArea: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Puts the toast at the same height as always, but in a layer of its own,
/// so it can sit above an open card.
struct UndoToastLayer<Toast: View>: View {
    let area: Anchor<CGRect>?
    let isInside: Bool
    @ViewBuilder let toast: Toast

    var body: some View {
        GeometryReader { proxy in
            if let area {
                let frame = proxy[area]
                Color.clear
                    .allowsHitTesting(false)
                    .overlay(alignment: .bottomLeading) { toast.undoToastPlacement(isInside: isInside, edge: .leading) }
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
    }
}
