// ProfileSection.swift — bottom row: active-profile picker + action buttons +
// saved-profile list.

import SwiftUI

struct ProfileSection: View {
    @EnvironmentObject var state: AppState
    /// The right-side Devices panel; a device icon opens it.
    @Binding var showSidebar: Bool
    /// Told to MainWindow, which sizes this panel.
    @Binding var heights: PanelHeights

    /// The panel's height without the profile list, and the list's own.
    @State private var headHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    private var measuredHeights: PanelHeights {
        if state.savedProfiles.isEmpty {
            return PanelHeights(minimum: headHeight, content: headHeight)
        }
        // At least about three profiles stay visible; the rest scroll.
        return PanelHeights(minimum: headHeight + 2 + min(listHeight, 54),
                            content: headHeight + 2 + listHeight)
    }

    // Tooltips of the action buttons: what the button does when enabled, why
    // it cannot be pressed when disabled. Kept short.
    private var saveTooltip: String {
        if !state.activeProfileIsSaved { return "No profile to save to" }
        return state.hasUnsavedChanges ? "Save changes" : "No changes to save"
    }
    private var deleteTooltip: String {
        state.activeProfileIsSaved ? "Delete profile" : "No profile to delete"
    }
    private var deleteMessage: String {
        guard let next = state.profileAfterDelete.map(state.title(of:)) else {
            return "This profile will be deleted. No profile is left, so your current values stay as a draft."
        }
        return "This profile will be deleted. Profile “\(next)” will be selected and set as active."
    }
    private var newTooltip: String {
        state.isDraftChanged ? "Create new profile" : "Make a change to create a new profile"
    }

    private var starTooltip: String {
        let device = state.currentOutputDevice
        if device.isEmpty { return "No output device." }
        if state.isSelectedProfileDefault { return "Default profile for \(device)." }
        if !state.activeProfileIsSaved { return "Save this profile before making it a default." }
        return "Make this the default profile for \(device)."
    }

    // "New Profile" prompt.
    @State private var newProfileName = ""
    @State private var newProfileSaveError: String? = nil

    @State private var showPasteSheet = false
    @State private var importAlert: (title: String, message: String)? = nil

    // Delete confirmation.
    @State private var confirmDelete = false
    @State private var deleteError: String? = nil

    private func createProfile() {
        newProfileSaveError = state.createProfile(named: newProfileName)
        if newProfileSaveError == nil { state.showNewProfilePrompt = false }
    }

    private var newProfilePrompt: some View {
        let typed = !newProfileName.trimmingCharacters(in: .whitespaces).isEmpty
        let problem = state.profileNameProblem(newProfileName)
        let fileName = Profile.fileName(forTitle: newProfileName)
        return VStack(alignment: .leading, spacing: 10) {
            Text("New Profile")
                .font(.headline)
            Text("Saves the current preamp and bands as a new profile.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Profile name", text: $newProfileName)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if problem == nil { createProfile() } }
            // No complaint about an empty field before the user types.
            if let message = newProfileSaveError ?? (typed ? problem : nil) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if typed {
                // The name is kept as typed inside the file; this is the
                // safe file name it is saved under.
                Text("File: \(fileName).txt")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { state.showNewProfilePrompt = false }
                    .keyboardShortcut(.cancelAction)
                Button("Create") { createProfile() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    /// Devices with EQ on in the profile in the dropdown.
    private var applicableDevices: [AppState.PanelDevice] { state.applicableDevices }

    /// Applicable device names, one per line, shown as the tooltip on the icons.
    private var devicesTooltip: String {
        applicableDevices.map(\.name).joined(separator: "\n")
    }

    /// Why nothing is heard on standby: the current output has EQ off.
    private var standbyNote: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.orange)
                .frame(width: 8, height: 8)
            Text("EQ not applied")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .help(state.eqOffReason ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.eqOffReason ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            head
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
            if !state.savedProfiles.isEmpty {
                ScrollView(.vertical) {
                    savedProfileList
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onChange(of: measuredHeights, initial: true) { _, new in heights = new }
    }

    private var savedProfileList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(state.savedProfiles, id: \.self) { name in
                Button {
                    state.loadProfile(named: name)
                } label: {
                    HStack(spacing: 6) {
                        if name == state.activeProfileName {
                            Image(systemName: "checkmark")
                                .font(.caption)
                                .foregroundStyle(.tint)
                        } else {
                            Text("  ")
                        }
                        Text(state.title(of: name))
                            .font(.callout)
                    }
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
            }
        }
        .padding(.leading, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Everything above the profile list.
    private var head: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Two rows sharing columns: section labels on top, their controls
            // below. The devices column only exists when devices are known.
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
              GridRow {
                Text("PROFILE")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !applicableDevices.isEmpty {
                    Text("APPLICABLE DEVICES")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(devicesTooltip)
                }
                // With no icons, the standby note still needs its label.
                if applicableDevices.isEmpty && state.eqStatus == .standby {
                    Text("APPLICABLE DEVICES")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
              }
              GridRow {
                HStack(spacing: 6) {
                // Star: filled = the selected profile is the default of the
                // device playing now. Unfilled = it is only being listened to;
                // click to make it that device's default.
                Button { state.makeSelectedProfileDefault() } label: {
                    Image(systemName: state.isSelectedProfileDefault ? "star.fill" : "star")
                        .foregroundStyle(state.isSelectedProfileDefault
                                         ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
                        .frame(width: 16, height: 14)
                }
                .buttonStyle(.plain)
                .disabled(!state.canMakeDefault)
                .help(starTooltip)
                .accessibilityLabel(starTooltip)

                // Picking a profile here selects it: it loads and is heard,
                // with its own device switches, but the device's default does
                // not change.
                Menu {
                    ForEach(state.savedProfiles, id: \.self) { name in
                        Button(name == state.currentDeviceDefault
                               ? "(Default) \(state.title(of: name))" : state.title(of: name)) {
                            state.loadProfile(named: name)
                        }
                    }
                    if state.savedProfiles.isEmpty {
                        Text("No saved profiles").disabled(true)
                    }
                } label: {
                    Text(state.isSelectedProfileDefault
                         ? "(Default) \(state.title(of: state.activeProfileName))"
                         : state.title(of: state.activeProfileName))
                        .lineLimit(1)
                        .frame(maxWidth: 380, alignment: .leading)
                }
                }

                // Devices with EQ on for the active profile. Any icon opens the
                // Devices panel; hovering lists their names.
                if !applicableDevices.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(applicableDevices) { device in
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) { showSidebar = true }
                            } label: {
                                Image(systemName: deviceIconName(device.name))
                                    .frame(width: 18, height: 14)
                                    .foregroundStyle(.tint)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(device.name)
                        }
                    }
                    .help(devicesTooltip)
                    .onReceive(NotificationCenter.default.publisher(
                        for: NSApplication.didBecomeActiveNotification)) { _ in
                        state.refreshDeviceState()
                    }
                }

                HStack(spacing: 12) {
                // In the free space after the icons, so nothing moves when it
                // appears. Gets the free width before the Spacer does.
                if state.eqStatus == .standby {
                    standbyNote.layoutPriority(1)
                }
                Spacer()

                // Icon-only action buttons with tooltips on hover. Every SF
                // Symbol has slightly different intrinsic dimensions, so we
                // force width AND height on the Image so all buttons render
                // the exact same size.
                // Order: save, create, delete, paste, import.
                Button {
                    state.saveActiveProfile()
                } label: {
                    Image(systemName: "arrow.down.doc")
                        .frame(width: 16, height: 14)
                }
                .accessibilityLabel("Save profile")
                .help(saveTooltip)
                .keyboardShortcut("s", modifiers: .command)
                // Enabled = there are changes to save. So the button itself
                // shows whether the preamp, a band or a device switch differs
                // from what is saved.
                .disabled(!state.hasUnsavedChanges || !state.activeProfileIsSaved)

                // Enabled once the preamp or a band differs from the saved
                // profile: the new profile is those changed values.
                Button { state.showNewProfilePrompt = true } label: {
                    Image(systemName: "plus")
                        .frame(width: 16, height: 14)
                }
                .accessibilityLabel("New profile")
                .help(newTooltip)
                .disabled(!state.isDraftChanged)
                .popover(isPresented: $state.showNewProfilePrompt, arrowEdge: .top) {
                    newProfilePrompt
                }
                .onChange(of: state.showNewProfilePrompt) { _, shown in
                    // Fresh prompt each time, also when opened from the menu.
                    if shown { newProfileName = ""; newProfileSaveError = nil }
                }

                Button(role: .destructive) { confirmDelete = true } label: {
                    Image(systemName: "trash")
                        .frame(width: 16, height: 14)
                }
                .accessibilityLabel("Delete profile")
                .help(deleteTooltip)
                .disabled(!state.activeProfileIsSaved)
                .alert("Delete “\(state.title(of: state.activeProfileName))”?",
                       isPresented: $confirmDelete) {
                    Button("Delete", role: .destructive) {
                        deleteError = state.deleteActiveProfile()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(deleteMessage)
                }
                .alert("Could not delete the profile",
                       isPresented: Binding(get: { deleteError != nil },
                                            set: { if !$0 { deleteError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(deleteError ?? "")
                }

                Button { showPasteSheet = true } label: {
                    Image(systemName: "clipboard")
                        .frame(width: 16, height: 14)
                }
                .accessibilityLabel("Paste profile")
                .help("Paste profile")
                .sheet(isPresented: $showPasteSheet) {
                    PasteProfileSheet().environmentObject(state)
                }

                // Import: file picker → check the file → add a copy as a new
                // profile. A failure, or lines that were left out, is reported.
                Button {
                    guard let url = ImportProfilePanel.run() else { return }
                    let result = state.importProfile(from: url)
                    if let message = result.message {
                        importAlert = (result.ok ? "Profile imported" : "Could not import the profile",
                                       message)
                    }
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .frame(width: 16, height: 14)
                }
                .accessibilityLabel("Import profile")
                .help("Import profile")
                .alert(importAlert?.title ?? "",
                       isPresented: Binding(get: { importAlert != nil },
                                            set: { if !$0 { importAlert = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(importAlert?.message ?? "")
                }
                }
              }
            }

            if !state.savedProfiles.isEmpty {
                Text("Saved profiles:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
    }
}
