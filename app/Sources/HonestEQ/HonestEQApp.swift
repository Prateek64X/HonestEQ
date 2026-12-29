// HonestEQ — SwiftUI app entry point.
// Design: docs/ui-design.md
//
// Native macOS: uses standard SwiftUI controls only (Slider, Toggle, Menu,
// TextField). No custom-drawn knobs. Menu-bar hybrid handling comes in a
// follow-up (currently just a normal Dock app with a titled window).

import SwiftUI
import AppKit

@main
struct HonestEQApp: App {
    @StateObject private var state = AppState()
    @StateObject private var daemon = DaemonBridge()
    /// Read by the daemon on each plug/unplug from the same defaults domain
    /// (`auto_switch_output_enabled()` in daemon/main.c). On by default.
    @AppStorage("autoSwitchOutput", store: UserDefaults(suiteName: "com.honesteq.audio"))
    private var autoSwitchOutput = true

    var body: some Scene {
        WindowGroup("HonestEQ") {
            MainWindow()
                .environmentObject(state)
                .environmentObject(daemon)
                .frame(minWidth: 900, minHeight: 600)
                .task {
                    // Wire the bridge to AppState exactly once. From now on
                    // every AppState mutation is auto-synced to the daemon
                    // via active_profile.txt + SIGHUP (debounced 150 ms).
                    daemon.bind(to: state)
                }
        }
        .windowStyle(.titleBar)
        .windowResizability(.contentSize)
        .commands {
            // HonestEQ > About HonestEQ: the standard macOS panel, with a
            // description and a link to the project.
            CommandGroup(replacing: .appInfo) {
                Button("About HonestEQ") { AboutPanel.show() }
            }
            // Standard macOS menu commands.
            CommandGroup(replacing: .newItem) {
                Button("New Profile…") { state.showNewProfilePrompt = true }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(!state.isDraftChanged)
            }
            CommandGroup(after: .toolbar) {
                // Shows the EQ state with the same names as the label under
                // the EQ switch (On / Standby / Off). The checkmark is the
                // switch itself; choosing the item flips it.
                Toggle("EQ: \(state.eqStatus.label)", isOn: $state.isEqActive)
                    .keyboardShortcut("1", modifiers: .command)
                Button("Open Profiles Folder") { state.openProfilesFolder() }
            }
            CommandMenu("Settings") {
                // After a plug or unplug: select HonestEQ if the new device
                // has its EQ on, otherwise select the device itself.
                Toggle("Auto-Switch Output to HonestEQ", isOn: $autoSwitchOutput)
                    .help("When a device is plugged in, select HonestEQ if that device has EQ on. When it is unplugged, go back to the speakers.")
            }
        }
    }
}

/// The About panel. macOS draws it: the app icon, the name and the version
/// (from the bundle, which the build stamps from the VERSION file). This adds
/// the text below them.
@MainActor
enum AboutPanel {
    static let projectURL = URL(string: "https://github.com/Prateek64X/HonestEQ")!

    static func show() {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        let credits = NSMutableAttributedString(
            string: "A system-wide parametric equalizer for macOS.\nFree and open source (GPL-3.0).\n\n",
            attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: centered])
        credits.append(NSAttributedString(
            string: "github.com/Prateek64X/HonestEQ",
            attributes: [.font: font, .link: projectURL, .paragraphStyle: centered]))

        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}
