// TopControlsView.swift — Pre-Amp / Dry-Wet / On-Off row at top of the window.
// docs/ui-design.md §"Top controls row"

import SwiftUI

struct TopControlsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        // One line, read left to right: name, slider, value.
        HStack(spacing: 24) {
            preamp       // its slider takes all remaining space
            wetDry
            onOff
        }
    }

    // MARK: Pre-Amp — primary control
    //
    // The slider covers the everyday range in 0.1 dB steps. Bigger values are
    // typed in the box; the slider then rests at its end.

    private static let preampSliderRange: ClosedRange<Double> = -12...12

    private var preampSlider: Binding<Double> {
        let range = Self.preampSliderRange
        return Binding(
            get: { min(range.upperBound, max(range.lowerBound, state.preampDb)) },
            set: { newValue in
                let shown = min(range.upperBound, max(range.lowerBound, state.preampDb))
                var stepped = newValue.rounded(toDecimals: 1)
                // Light magnet at 0, only while dragging, so arrow keys can
                // still step through 0.1 and 0.2.
                let dragging = NSEvent.pressedMouseButtons & 1 == 1
                if dragging && abs(stepped) <= 0.2 { stepped = 0 }
                // A click that doesn't move the knob keeps a typed value
                // such as -18 dB.
                guard stepped != shown else { return }
                state.preampDb = stepped
                if dragging && stepped == 0 {
                    // One soft trackpad tap on landing at 0.
                    NSHapticFeedbackManager.defaultPerformer
                        .perform(.alignment, performanceTime: .now)
                }
            }
        )
    }

    private var preamp: some View {
        HStack(spacing: 8) {
            Text("Pre-Amp")
                .fixedSize()

            // The binding rounds to 0.1 dB. `step:` would draw tick marks.
            Slider(value: preampSlider, in: Self.preampSliderRange)
                .accessibilityLabel("Pre-Amp")

            ValueField(value: $state.preampDb, decimals: 1, unit: "dB", range: -60...60,
                       warnAbove: Self.preampSliderRange.upperBound)
        }
    }

    // MARK: Dry / Wet — compact secondary control

    private var wetDry: some View {
        HStack(spacing: 8) {
            Text("Dry/Wet")
                .fixedSize()

            Slider(value: $state.wetPercent, in: 0...100)
                .frame(width: 120)
                .accessibilityLabel("Dry/Wet")

            ValueField(value: $state.wetPercent, decimals: 0, unit: "%", range: 0...100)
        }
    }

    // MARK: On / Off

    private var onOff: some View {
        HStack(spacing: 8) {
            Text("EQ")
                .fixedSize()

            // DotSwitch doesn't draw this title; VoiceOver reads it. Standby is
            // named here because on screen only the dot's colour shows it.
            Toggle(state.eqStatus == .standby ? "EQ, Standby" : "EQ",
                   isOn: $state.isEqActive)
                .toggleStyle(DotSwitchStyle(dot: eqDotColor))
        }
        // Without this the gap beside the label and the corners show no tooltip.
        .contentShape(Rectangle())
        .help(state.eqOffReason ?? "EQ is ON")
    }

    /// Colour of the light in the switch's handle.
    private var eqDotColor: Color {
        switch state.eqStatus {
        case .on:      .green
        case .standby: .orange
        case .off:     .red
        }
    }
}

// MARK: - Editable numeric field
//
// Native macOS bordered TextField that's always editable — value visible
// as an input at all times, drag the paired slider OR type directly.
// Two-way binding via SwiftUI's built-in Double formatter.

struct ValueField: View {
    @Binding var value: Double
    let decimals: Int
    let unit: String
    let range: ClosedRange<Double>
    /// Values above this are shown in orange, as a loudness warning.
    var warnAbove: Double? = nil

    private var isLoud: Bool { warnAbove.map { value > $0 } ?? false }

    /// Rounds what the user types. Values loaded from a profile stay exact.
    private var typedValue: Binding<Double> {
        Binding(get: { value }, set: { value = $0.rounded(toDecimals: decimals) })
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField(
                "",
                value: typedValue,
                format: .number.precision(.fractionLength(decimals))
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 64)
            .multilineTextAlignment(.trailing)
            .foregroundStyle(isLoud ? Color.orange : Color.primary)
            .help(isLoud ? "Very loud. HonestEQ has no limiter, so lower your volume first." : "")
            .onChange(of: value) { _, newValue in
                if newValue < range.lowerBound { value = range.lowerBound }
                if newValue > range.upperBound { value = range.upperBound }
            }

            Text(unit)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }
}

private extension Double {
    func rounded(toDecimals decimals: Int) -> Double {
        let scale = pow(10.0, Double(decimals))
        return (self * scale).rounded() / scale + 0   // + 0 turns -0.0 into 0.0
    }
}
