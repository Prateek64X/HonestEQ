// DevicesSidebar.swift — right-side collapsible panel.
// docs/ui-design.md §"Sidebar (right side)"
//
// The real output devices, each with its default profile and a switch: EQ on
// or off for that device. A switch saves DeviceProfiles.plist, the file the
// daemon reads. Plan and rules: docs/devices-panel-plan.md
//
// This mirrors Peace EQ's per-device enable/disable model — plug in
// different headphones, HonestEQ automatically applies (or bypasses) EQ
// based on the toggle you set for that device.
//
// Peace calls output devices "Speakers" in its UI; the more common
// macOS phrasing is just "Output". We use "Output" here for consistency
// with Sound Settings.

import SwiftUI

struct DevicesSidebar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DEVICES")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("Turn EQ on or off per device")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                ForEach(state.panelDevices) { device in
                    deviceRow(device)
                }
            }

            Spacer()

            Text("Each device plays its default profile when it is plugged in. To change a default, select a profile and click the star while that device is playing. EQ is heard when HonestEQ is the system output.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .background(.regularMaterial)
    }

    private func deviceRow(_ device: AppState.PanelDevice) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: deviceIconName(device.name))
                        .foregroundStyle(.secondary)
                    Text(device.name)
                        .font(.callout)
                        .foregroundStyle(device.connected ? .primary : .secondary)
                        .lineLimit(1)
                }
                if device.isCurrentOutput {
                    Text("Current output")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                } else if !device.connected {
                    Text("Not connected")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { device.on },
                set: { state.setDevice(device.name, enabled: $0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
                // Turning off is always allowed. Turning on needs a profile:
                // the device's default, or a saved profile to become it.
                .disabled(!device.on && device.defaultProfile == nil && !state.activeProfileIsSaved)
                .accessibilityLabel("EQ for \(device.name)")
        }
    }
}

/// SF Symbol for an output device, guessed from its name. Shared with the
/// "Applicable devices" icons in ProfileSection.
func deviceIconName(_ name: String) -> String {
    let lower = name.lowercased()
    if lower.contains("speaker") { return "speaker.wave.2.fill" }
    if lower.contains("usb")     { return "cable.connector" }
    if lower.contains("airpod")  { return "airpodspro" }
    return "headphones"
}
