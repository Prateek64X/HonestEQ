// BottomPanelSplit.swift — shares the window's height between the bands and
// the bottom panel, with a line between them that can be dragged.

import SwiftUI

/// What the bottom panel needs, measured by the panel itself.
struct PanelHeights: Equatable {
    var minimum: CGFloat = 0
    var content: CGFloat = 0
}

/// Places three views top to bottom: bands, line, panel. The panel gets the
/// height the user wants, and the bands the rest. Both keep their minimum, and
/// height the bands can't use (their sliders have a maximum) goes to the panel.
struct BottomPanelSplit: Layout {
    let wantedPanelHeight: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = subviews
            .map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)).width }
            .max() ?? 0
        let around = height(of: subviews[1], width: width) + 2 * spacing
        let bands = height(of: subviews[0], width: width)
        let panel = height(of: subviews[2], width: width)
        let ideal = bands + around + max(panel, wantedPanelHeight)
        return CGSize(width: width, height: max(bands + around + panel, proposal.height ?? ideal))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                       cache: inout ()) {
        let line = height(of: subviews[1], width: bounds.width)
        let available = bounds.height - line - 2 * spacing
        let bandsMin = height(of: subviews[0], width: bounds.width)
        let bandsMax = height(of: subviews[0], width: bounds.width, offered: .infinity)
        let panelMin = height(of: subviews[2], width: bounds.width)
        let panel = max(min(wantedPanelHeight, available - bandsMin),
                        available - bandsMax,
                        panelMin)

        var y = bounds.minY
        for (view, height) in zip(subviews, [available - panel, line, panel]) {
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }

    /// A view's height when offered `offered`; 0 gives its minimum.
    private func height(of view: LayoutSubview, width: CGFloat, offered: CGFloat = 0) -> CGFloat {
        view.sizeThatFits(ProposedViewSize(width: width, height: offered)).height
    }
}

/// The line above the bottom panel. Drag it to resize the panel; double-click
/// it to go back to the height of the panel's content.
struct PanelDivider: View {
    /// The panel's height on screen now.
    let shownHeight: CGFloat
    @Binding var dragHeight: CGFloat?
    /// Saved height; 0 = as tall as the content.
    @Binding var chosenHeight: Double

    @State private var startHeight: CGFloat? = nil

    var body: some View {
        Divider()
            .overlay {
                // A 1 pt line is too thin to grab.
                Color.clear
                    .frame(height: 11)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                    }
                    .onTapGesture(count: 2) { chosenHeight = 0 }
                    .gesture(drag)
            }
            .accessibilityElement()
            .accessibilityLabel("Bottom panel height")
            .accessibilityAdjustableAction { direction in
                chosenHeight = Double(max(1, shownHeight + (direction == .increment ? 20 : -20)))
            }
    }

    private var drag: some Gesture {
        // Global: the line itself moves during the drag.
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                let start = startHeight ?? shownHeight
                startHeight = start
                dragHeight = start - value.translation.height
            }
            .onEnded { _ in
                // A drag past the top limit saves the limit. The panel can also
                // be taller than asked for, in a tall window; then the smaller
                // height is kept for when the window shrinks.
                chosenHeight = Double(max(1, min(dragHeight ?? shownHeight, shownHeight)))
                startHeight = nil
                dragHeight = nil
            }
    }
}
