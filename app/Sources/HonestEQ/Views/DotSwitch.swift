// DotSwitch.swift — a macOS-style switch with a coloured light in its handle.
// NSSwitch can't draw inside its handle, and a dot laid on top of it moves
// separately, so the EQ switch is drawn here. Sizes match macOS 26's switch.

import SwiftUI

struct DotSwitchStyle: ToggleStyle {
    let dot: Color

    func makeBody(configuration: Configuration) -> some View {
        DotSwitch(isOn: configuration.$isOn, dot: dot)
            // VoiceOver sees a native switch.
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
    }
}

private struct DotSwitch: View {
    @Binding var isOn: Bool
    let dot: Color

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Handle position during a drag, nil otherwise.
    @State private var dragX: CGFloat? = nil

    private static let size = CGSize(width: 54, height: 24)
    /// Distance of the handle's centre from the middle, at either end.
    private static let travel: CGFloat = 9

    private var restX: CGFloat { isOn ? Self.travel : -Self.travel }
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

    private var trackColor: Color {
        if !isOn { return .primary.opacity(0.115) }
        // Like native controls, no accent colour in a window that is not active.
        return windowState == .inactive ? .primary.opacity(0.165) : .accentColor
    }

    var body: some View {
        Capsule()
            .fill(trackColor)
            .frame(width: Self.size.width, height: Self.size.height)
            .overlay {
                // One piece: the dot is part of the handle.
                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.2), radius: 2.5, y: 0.5)
                    .overlay { Circle().fill(dot).frame(width: 10, height: 10) }
                    .frame(width: 32, height: 20)
                    .offset(x: dragX ?? restX)
            }
            .animation(motion, value: isOn)
            .animation(motion, value: dragX == nil)
            // Only the handle animates, not the switch's place in the row.
            .geometryGroup()
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .gesture(drag)
            .focusable(interactions: .activate)
            .onKeyPress(.space) {
                isOn.toggle()
                return .handled
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // The first few points still count as a click.
                guard dragX != nil || abs(value.translation.width) > 3 else { return }
                dragX = min(Self.travel, max(-Self.travel, restX + value.translation.width))
            }
            .onEnded { value in
                if let x = dragX {
                    dragX = nil
                    if (x > 0) != isOn { isOn.toggle() }
                } else if CGRect(origin: .zero, size: Self.size).contains(value.location) {
                    isOn.toggle()
                }
            }
    }
}
