// AppState.swift — single source of truth for the UI.
// Every SwiftUI view reads from and writes to this object via @EnvironmentObject.
// State mutations are auto-synced to the running C daemon by DaemonBridge
// (see Services/DaemonBridge.swift) via active_profile.txt + SIGHUP.

import Combine
import CoreServices   // FSEvents
import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    // MARK: Top controls
    @Published var preampDb: Double = 0.0 {      // -60...+60
        didSet { updateDraftChanged() }
    }
    @Published var wetPercent: Double = 100.0    // 0...100
    @Published var isEqActive: Bool = true

    // MARK: Bands
    @Published var bands: [Band] = [] {
        didSet { updateDraftChanged() }
    }

    // MARK: Profiles
    @Published var activeProfileName: String = "No profile" {
        didSet { updateDeviceBypassed() }
    }
    /// File names in Profiles/ without ".txt" — the identity of a profile
    /// (DeviceProfiles.plist and the daemon refer to it). Sorted by title.
    @Published var savedProfiles: [String] = []
    /// File name → the name shown in the UI (the file's first "# ..." line).
    @Published private(set) var profileTitles: [String: String] = [:]

    /// The name to show for a profile. Falls back to the file name.
    func title(of profile: String) -> String { profileTitles[profile] ?? profile }

    /// Why `raw` cannot be the name of a new profile, or nil when it can.
    func profileNameProblem(_ raw: String) -> String? {
        Profile.nameProblem(raw, existingFiles: savedProfiles,
                            existingTitles: savedProfiles.map(title(of:)))
    }

    /// The selected profile as it is saved on disk, kept in memory. The
    /// editor's sliders are the draft; this is what the draft is compared
    /// with. nil = no saved profile is loaded.
    private var savedProfile: Profile? = nil {
        didSet { updateDraftChanged() }
    }

    /// The draft differs from the saved profile (or there is no saved profile
    /// yet). Enables the New Profile button. A stored flag, not a computed
    /// one: it is re-checked only when the preamp, the bands or the saved
    /// profile change, and published only when the answer flips — so moving
    /// a value away and back to the saved one clears it again.
    @Published private(set) var isDraftChanged = true

    private func updateDraftChanged() {
        let changed = savedProfile?.differs(fromPreampDb: preampDb, bands: bands) ?? true
        if changed != isDraftChanged { isDraftChanged = changed }
    }

    /// Shows the "New Profile" name prompt (ProfileSection). Set by the +
    /// button and by File > New Profile.
    @Published var showNewProfilePrompt = false

    // MARK: Devices
    /// One entry of DeviceProfiles.plist — the same file the daemon reads to
    /// decide which profile, if any, applies to an output device.
    struct DeviceProfile: Identifiable, Equatable {
        let name: String
        /// The device's default profile ("" = none).
        let profile: String
        /// EQ on or off in the default profile.
        let enabled: Bool
        /// The profiles that have EQ on for this device.
        let onIn: Set<String>
        var id: String { name }
        /// Same rule as the daemon: EQ shapes audio only with a real profile.
        var eqOn: Bool { enabled && !profile.isEmpty && profile != "flat" }
    }
    @Published var deviceProfiles: [DeviceProfile] = []
    /// Output devices macOS reports right now (not HonestEQ itself).
    @Published var connectedDevices: [String] = []

    /// Switches of the Devices panel that differ from what is saved for the
    /// selected profile: device name → EQ on. Heard at once, stored by Save,
    /// dropped when a profile is loaded — the same as the sliders.
    @Published private(set) var switchEdits: [String: Bool] = [:] {
        didSet { updateDeviceBypassed() }
    }

    /// EQ on or off for `device` in the selected profile, as saved.
    private func savedSwitch(_ device: String) -> Bool {
        guard let entry = deviceProfiles.first(where: { $0.name == device }) else { return false }
        // Values that are not a saved profile have no switches of their own.
        return activeProfileIsSaved ? entry.onIn.contains(activeProfileName) : entry.eqOn
    }

    /// EQ on or off for `device` in the selected profile, as on the screen.
    func isDeviceOn(_ device: String) -> Bool { switchEdits[device] ?? savedSwitch(device) }

    /// There is something for Save to write: the EQ or a device switch.
    var hasUnsavedChanges: Bool { isDraftChanged || !switchEdits.isEmpty }

    /// One row of the Devices panel, for the profile in the dropdown.
    struct PanelDevice: Identifiable {
        let name: String
        let connected: Bool
        let isCurrentOutput: Bool
        /// EQ is on for this device in the selected profile.
        let on: Bool
        /// The device's default profile, if it has one.
        let defaultProfile: String?
        var id: String { name }
    }

    /// Connected devices first, then saved devices that are unplugged.
    var panelDevices: [PanelDevice] {
        let saved = deviceProfiles.map(\.name).filter { !connectedDevices.contains($0) }
        return (connectedDevices + saved).map { name in
            let entry = deviceProfiles.first { $0.name == name }
            return PanelDevice(
                name: name,
                connected: connectedDevices.contains(name),
                isCurrentOutput: name == currentOutputDevice,
                on: isDeviceOn(name),
                defaultProfile: (entry?.profile.isEmpty == false) ? entry?.profile : nil)
        }
    }

    // Default vs selected (docs/devices-panel-plan.md):
    //   default  — per device, saved in DeviceProfiles.plist; what the device
    //              comes back to when it is plugged in. Set with the star, or
    //              by switching the device on in a profile and saving.
    //   selected — `activeProfileName`: the profile in the dropdown, loaded in
    //              the editor and heard now. Temporary; not saved per device.
    // Each profile also has its own device switches, in the same file.

    /// Devices with EQ on in the selected profile.
    var applicableDevices: [PanelDevice] { panelDevices.filter(\.on) }

    /// Only a profile that exists as a file can be a default.
    var activeProfileIsSaved: Bool { savedProfiles.contains(activeProfileName) }

    /// Default profile of the device that is playing now, if it has one.
    var currentDeviceDefault: String? {
        panelDevices.first(where: \.isCurrentOutput)?.defaultProfile
    }

    /// The selected profile is the current device's default: the star is filled.
    var isSelectedProfileDefault: Bool {
        currentDeviceDefault != nil && currentDeviceDefault == activeProfileName
    }

    /// The star can be clicked: there is a device, and a saved profile that
    /// is not already its default.
    var canMakeDefault: Bool {
        !currentOutputDevice.isEmpty && activeProfileIsSaved && !isSelectedProfileDefault
    }
    /// The physical device the daemon currently routes to (daemon-state.plist).
    @Published var currentOutputDevice: String = ""
    /// True when EQ is off for that device in the selected profile.
    /// DaemonBridge then writes a flat profile, so the profile shown in the
    /// UI is not what is heard.
    @Published private(set) var deviceBypassed: Bool = false

    /// Called whenever something it depends on changes: the selected profile,
    /// a switch, the saved switches or the current output.
    private func updateDeviceBypassed() {
        let device = currentOutputDevice
        // Before the first profile is saved, a new device has no switch that
        // could be turned on: do not hold back the values on the screen.
        let hasSwitch = activeProfileIsSaved || deviceProfiles.contains { $0.name == device }
        let bypassed = !device.isEmpty && hasSwitch && !isDeviceOn(device)
        if bypassed != deviceBypassed { deviceBypassed = bypassed }
    }

    /// What the EQ is doing, as opposed to where the EQ switch is.
    ///   on      — switch on, and the current device has EQ on
    ///   standby — switch on, but the current device has EQ off; it starts
    ///             by itself when an applicable device becomes active
    ///   off     — switch off; flat on every device
    enum EqStatus {
        case on, standby, off
        /// The one name of each state, used by the View menu.
        var label: String {
            switch self {
            case .on:      return "On"
            case .standby: return "Standby"
            case .off:     return "Off"
            }
        }
    }

    var eqStatus: EqStatus {
        !isEqActive ? .off : (deviceBypassed ? .standby : .on)
    }

    /// Why the shown profile is not being applied, or nil when it is.
    /// Tooltip of the EQ switch in TopControlsView and of the standby note
    /// in ProfileSection.
    var eqOffReason: String? {
        switch eqStatus {
        case .on:      return nil
        case .off:     return "EQ is OFF"
        case .standby: return "Standby: No applicable device is active "
                            + "(current output: \(currentOutputDevice))"
        }
    }

    /// Last named profile loaded, so the UI can show it again after the
    /// daemon replaced active_profile.txt with its flat "EQ off" file.
    private static let lastProfileKey = "lastProfileName"
    /// First line the daemon writes into that flat file (daemon/main.c,
    /// write_flat_active_profile). It is a marker, not a profile name.
    private static let bypassMarker = "HonestEQ — EQ off"

    // File paths.
    private let supportDir: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/HonestEQ")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()
    private var activeProfilePath: URL {
        supportDir.appendingPathComponent("active_profile.txt")
    }
    private var profilesDir: URL {
        let d = supportDir.appendingPathComponent("Profiles")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // FSEvents stream — watches ~/Library/Application Support/HonestEQ/Profiles/
    // so new/deleted profile files appear in the picker without an app relaunch.
    private var profilesWatcher: FSEventStreamRef?

    init() {
        refreshDeviceState(followDevice: false)   // before the profile load
        loadActiveProfileFromDisk()
        refreshSavedProfileList()
        startWatchingProfilesFolder()
        connectedDevices = OutputDevices.connectedNames()
        OutputDevices.onListChange { [weak self] in
            // Listener block runs on the main queue.
            MainActor.assumeIsolated {
                self?.connectedDevices = OutputDevices.connectedNames()
            }
        }
    }

    deinit {
        stopWatchingProfilesFolder()
    }

    // MARK: Profile I/O

    private func loadActiveProfileFromDisk() {
        guard let text = try? String(contentsOf: activeProfilePath, encoding: .utf8) else {
            // No active profile — provide a sensible default so the UI isn't empty.
            self.activeProfileName = "(no profile loaded)"
            self.bands = Self.defaultBands()
            self.preampDb = 0
            return
        }
        // Name from the first `# ...` line, if any.
        var header: String? = nil
        if let firstLine = text.split(whereSeparator: \.isNewline).first,
           firstLine.hasPrefix("#") {
            header = firstLine.dropFirst().trimmingCharacters(in: .whitespaces)
        }

        // The active profile name must be a file name in Profiles/, because
        // DeviceProfiles.plist refers to profiles by file name. The header is
        // one only when this app wrote the file. When the daemon copied a
        // profile in, the header is that file's own title line, and when the
        // daemon bypassed, it is the marker. Then use, in order: the current
        // device's profile, the last profile loaded, any device's profile.
        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(
                atPath: profilesDir.appendingPathComponent("\(name).txt").path)
        }
        let isMarker = header?.hasPrefix(Self.bypassMarker) == true
        let current = deviceProfiles.first { $0.name == currentOutputDevice }
        let known = [current.flatMap { $0.eqOn ? $0.profile : nil },
                     UserDefaults.standard.string(forKey: Self.lastProfileKey),
                     deviceProfiles.first(where: \.eqOn)?.profile]
            .compactMap { $0 }
            .first(where: exists)

        // While EQ is off for the current device the file holds flat bands,
        // not the user's profile: show the saved profile instead. It is the
        // one named in the file, unless the daemon wrote the file.
        let profile = Profile.parse(text: text, name: "Active")
        let isFlat = profile.preampDb == 0 && profile.bands.allSatisfy { $0.gainDb == 0 }
        let named = header.flatMap { !isMarker && exists($0) ? $0 : nil }
        if isFlat || isMarker, let name = named ?? known, loadProfile(named: name) { return }

        self.preampDb = profile.preampDb
        self.bands = profile.bands.isEmpty ? Self.defaultBands() : profile.bands
        if let named {
            self.activeProfileName = named
        } else if let known {
            self.activeProfileName = known
        } else {
            self.activeProfileName = isMarker ? "(no profile loaded)" : (header ?? "Active profile")
        }
        // The file just read is the working copy, which can hold unsaved
        // edits. The baseline for "changed" is the saved profile itself.
        let savedURL = profilesDir.appendingPathComponent("\(activeProfileName).txt")
        if let saved = try? String(contentsOf: savedURL, encoding: .utf8) {
            savedProfile = Profile.parse(text: saved, name: activeProfileName)
        }
    }

    func refreshSavedProfileList() {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: profilesDir, includingPropertiesForKeys: nil)) ?? []
        var titles: [String: String] = [:]
        for url in entries where url.pathExtension == "txt" {
            let file = url.deletingPathExtension().lastPathComponent
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            titles[file] = Profile.title(inText: text) ?? file
        }
        let names = titles.keys.sorted {
            titles[$0]!.localizedCaseInsensitiveCompare(titles[$1]!) == .orderedAscending
        }
        // Only on change: the folder watcher now also fires for the app's
        // own active_profile.txt writes.
        if titles != profileTitles { profileTitles = titles }
        if names != savedProfiles {
            savedProfiles = names
            updateDeviceBypassed()
        }
    }

    /// Re-reads DeviceProfiles.plist and the daemon's current output device.
    /// Called at launch and whenever a file in the support folder changes.
    /// With `followDevice`, a switch to another device loads that device's
    /// default profile and its switches — the same thing the daemon does on
    /// its side.
    func refreshDeviceState(followDevice: Bool = true) {
        let url = supportDir.appendingPathComponent("DeviceProfiles.plist")
        let map = NSDictionary(contentsOf: url) as? DeviceProfilesFile.Map ?? [:]
        let profiles = map.map { name, entry -> DeviceProfile in
            let profile = entry["profile"] as? String ?? ""
            let switches = entry[DeviceProfilesFile.switchesKey] as? [String: Bool] ?? [:]
            return DeviceProfile(
                name: name,
                profile: profile,
                enabled: entry["enabled"] as? Bool ?? false,
                onIn: Set(switches.keys).union([profile])
                    .filter { DeviceProfilesFile.isOn(entry, in: $0) })
        }
        .sorted { $0.name < $1.name }

        let stateURL = supportDir.appendingPathComponent("daemon-state.plist")
        let device = (NSDictionary(contentsOf: stateURL)?["outputDeviceName"] as? String) ?? ""
        let deviceChanged = device != currentOutputDevice

        // Assign only on change: this runs on every file event, and each
        // @Published assignment redraws the views that read it.
        if profiles != deviceProfiles { deviceProfiles = profiles }
        if deviceChanged { currentOutputDevice = device }
        if followDevice, deviceChanged,
           let entry = profiles.first(where: { $0.name == device }),
           !entry.profile.isEmpty, entry.profile != "flat" {
            loadProfile(named: entry.profile)
        }
        // A switch that now matches the file is no longer an unsaved change.
        let edits = switchEdits.filter { $0.value != savedSwitch($0.key) }
        if edits != switchEdits { switchEdits = edits }
        updateDeviceBypassed()
    }

    /// Applies one edit to DeviceProfiles.plist and re-reads it, which
    /// updates the star, the icons and the panel.
    /// Returns the map as it was before the edit (nil if the save failed),
    /// so a caller can put it back.
    @discardableResult
    private func editDeviceProfiles(_ change: (DeviceProfilesFile.Map) -> DeviceProfilesFile.Map)
        -> DeviceProfilesFile.Map? {
        let url = supportDir.appendingPathComponent("DeviceProfiles.plist")
        let old = NSDictionary(contentsOf: url) as? DeviceProfilesFile.Map ?? [:]
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: change(old), format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
        } catch {
            print("editDeviceProfiles: could not save \(url.path) - \(error)")
            return nil
        }
        refreshDeviceState(followDevice: false)
        return old
    }

    /// A switch in the Devices panel: EQ on or off for `device` in the
    /// selected profile. Heard at once if the device is playing; saved with
    /// the profile.
    func setDevice(_ device: String, enabled: Bool) {
        guard !enabled || activeProfileIsSaved else { return }
        switchEdits[device] = enabled == savedSwitch(device) ? nil : enabled
    }

    /// The star: the selected profile becomes the default of the device that
    /// is playing now, with EQ on, and this is saved at once. The daemon
    /// applies it the next time the device is plugged in.
    func makeSelectedProfileDefault() {
        guard canMakeDefault else { return }
        let device = currentOutputDevice
        let saved = editDeviceProfiles {
            DeviceProfilesFile.saving($0, profile: activeProfileName, switches: [device: true])
        }
        if saved != nil { switchEdits[device] = nil }
    }

    // MARK: - Load a named profile into the active buffer
    //
    // Reads `Profiles/<name>.txt`, parses it, and overwrites the current
    // AppState (preamp + bands + active name). DaemonBridge auto-observes
    // these @Published changes and pushes them to active_profile.txt +
    // SIGHUP → daemon hot-swaps → audio changes within ~250 ms.
    //
    // Follows the document-editor pattern described in docs/technical-plan.md
    // §M5: named profiles are read-only source, active_profile.txt is the
    // live buffer. Loading = copying source to buffer. Later edits to the
    // buffer do NOT modify the named source until Save is clicked.
    @discardableResult
    func loadProfile(named name: String) -> Bool {
        let path = profilesDir.appendingPathComponent("\(name).txt")
        guard let text = try? String(contentsOf: path, encoding: .utf8) else {
            print("loadProfile: could not read \(path.path)")
            return false
        }
        let profile = Profile.parse(text: text, name: name)
        // The panel shows this profile's saved switches from here on.
        if !switchEdits.isEmpty { switchEdits = [:] }
        // Mutate published fields — DaemonBridge picks these up through
        // its Combine subscription and syncs to the daemon.
        self.preampDb = profile.preampDb
        self.bands = profile.bands.isEmpty ? Self.defaultBands() : profile.bands
        self.activeProfileName = name
        self.savedProfile = Profile(name: name, preampDb: preampDb, bands: bands)
        UserDefaults.standard.set(name, forKey: Self.lastProfileKey)
        return true
    }

    // MARK: - Save the current buffer back to the loaded profile
    //
    // Writes the current UI state (bands + preamp — NOT wet% or EQ on/off,
    // which are runtime knobs applied only inside DaemonBridge) to
    // ~/Library/Application Support/HonestEQ/Profiles/<activeProfileName>.txt
    // via atomic .tmp+rename. The result is a clean, reproducible saved
    // profile that will parse back into identical bytes on next load.
    //
    // Changed device switches go to DeviceProfiles.plist; the profile file
    // itself holds no device data, so it can be shared. Each of the two files
    // is written only if its part changed.
    //
    // Returns true on success, false if there's nothing to save
    // (empty/placeholder profile name) or the file write failed.
    @discardableResult
    func saveActiveProfile() -> Bool {
        let name = activeProfileName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty,
              name != "Active profile",
              name != "(no profile loaded)" else {
            print("saveActiveProfile: no valid loaded profile to save into")
            return false
        }
        if isDraftChanged, !saveCurve(to: name) { return false }
        if !switchEdits.isEmpty {
            // The re-read after the edit clears `switchEdits`.
            let edits = switchEdits
            return editDeviceProfiles {
                DeviceProfilesFile.saving($0, profile: name, switches: edits)
            } != nil
        }
        return true
    }

    /// The preamp and the bands on the screen → Profiles/<name>.txt.
    private func saveCurve(to name: String) -> Bool {
        // Serialize the CURRENT UI state — not the file on disk. The file
        // on disk (active_profile.txt) has wet%/EQ-off bypass applied by
        // DaemonBridge before writing, which is a runtime effect; the
        // saved named profile should be the clean shape the user sees.
        let profile = Profile(name: name, preampDb: preampDb, bands: bands)
        let destURL = profilesDir.appendingPathComponent("\(name).txt")
        // Keep the file's own name and notes. The Name, HonestEQ version and
        // Date lines are written fresh; the preamp and bands are rewritten.
        let existing = ProfileText.read((try? String(contentsOf: destURL, encoding: .utf8)) ?? "")
        let text = profile.serialize(header: ProfileText.header(
            name: existing.name ?? title(of: name), notes: existing.notes))

        do {
            try text.write(to: destURL, atomically: true, encoding: .utf8)
            savedProfile = profile
            // FSEvents will pick up the change and refresh the list, but
            // do it immediately so the UI feels instant.
            refreshSavedProfileList()
            return true
        } catch {
            print("saveActiveProfile: write failed - \(error)")
            return false
        }
    }

    // MARK: - Create a new profile from the editor's current values
    //
    // Saves the current preamp and bands as Profiles/<safe name>.txt, gives it
    // the device switches on the screen, selects it, and makes it the default
    // of the current device if that device has EQ on. The profile that was
    // loaded before is not changed.
    //
    // Returns nil on success, or the message to show under the name field.
    func createProfile(named raw: String) -> String? {
        // What the user typed is the title, stored inside the file and shown
        // in the UI. The file name is a safe form of it.
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        refreshSavedProfileList()
        if let problem = profileNameProblem(title) { return problem }
        let name = Profile.fileName(forTitle: title)
        let text = Profile(name: title, preampDb: preampDb, bands: bands)
            .serialize(header: ProfileText.header(name: title, notes: []))
        do {
            try text.write(to: profilesDir.appendingPathComponent("\(name).txt"),
                           atomically: true, encoding: .utf8)
        } catch {
            return "Could not save the profile: \(error.localizedDescription)"
        }
        adoptNewProfile(name)
        return nil
    }

    /// What happens to every profile that was just added (New, Paste, Import):
    /// it starts with the device switches on the screen, it is selected, and
    /// it becomes the default of the current device if that device has EQ on,
    /// is new to the app, or no saved profile was selected. Otherwise a device
    /// with EQ off is left alone.
    private func adoptNewProfile(_ name: String) {
        let on = Set(applicableDevices.map(\.name))
        let current = currentOutputDevice
        let useForCurrent = on.contains(current)
            || !activeProfileIsSaved
            || !deviceProfiles.contains { $0.name == current }
        refreshSavedProfileList()
        editDeviceProfiles { DeviceProfilesFile.addingProfile($0, name, onDevices: on) }
        loadProfile(named: name)
        if useForCurrent { makeSelectedProfileDefault() }
    }

    // MARK: - Add a profile that came from outside (Paste dialog, Import)
    //
    // Writes Profiles/<safe name>.txt with the name line, the notes, the
    // preamp and the bands, then treats it like a profile made with New
    // (adoptNewProfile). The pasted text or the chosen file is not kept as
    // it is: the copy is rewritten in HonestEQ's own layout.
    //
    // Returns nil on success, or the message to show.
    func addImportedProfile(named raw: String, from pasted: ImportedProfile) -> String? {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        refreshSavedProfileList()
        if let problem = pasted.problem ?? profileNameProblem(title) { return problem }
        let name = Profile.fileName(forTitle: title)
        let text = Profile(name: title, preampDb: pasted.profile.preampDb, bands: pasted.profile.bands)
            .serialize(header: ProfileText.header(name: title, notes: pasted.notes))
        do {
            try text.write(to: profilesDir.appendingPathComponent("\(name).txt"),
                           atomically: true, encoding: .utf8)
        } catch {
            return "Could not save the profile: \(error.localizedDescription)"
        }
        adoptNewProfile(name)
        return nil
    }

    // MARK: - Import a profile from a file (Import button)

    struct ImportResult {
        let ok: Bool
        /// Shown to the user: the reason for a failure, or a note about a
        /// success that left lines out. nil = success with nothing to say.
        let message: String?
    }

    /// Reads `url`, checks that it is a profile (either format), and adds a
    /// copy of it in the Peace format. The name comes from the file (Name
    /// line, else file name) and gets a number when a profile with that name
    /// is already there.
    func importProfile(from url: URL) -> ImportResult {
        let fileName = url.deletingPathExtension().lastPathComponent
        // All checks of the file and its text are in the shared reader.
        let imported = ImportedProfile.inspect(fileAt: url)
        guard imported.problem == nil else {
            return ImportResult(ok: false, message: imported.problem)
        }

        refreshSavedProfileList()
        let base = imported.title(fileName: fileName)
        let title = ImportedProfile.uniqueTitle(base) {
            Profile.nameProblem($0, existingFiles: savedProfiles,
                                existingTitles: savedProfiles.map(title(of:))) != nil
        }
        if let problem = addImportedProfile(named: title, from: imported) {
            return ImportResult(ok: false, message: problem)
        }
        let left = imported.ignored.count
        return ImportResult(ok: true, message: left == 0 ? nil
            : "\(left) line\(left == 1 ? " was" : "s were") not supported and left out.")
    }

    /// View > Open Profiles Folder. The path is built from the home folder
    /// of whoever runs the app, so it is right for every user and Mac.
    func openProfilesFolder() {
        NSWorkspace.shared.open(profilesDir)
    }

    // MARK: - Delete the selected profile
    //
    // Order matters. The device file is updated FIRST, the profile file is
    // moved to the Trash SECOND. If the second step fails, nothing points at
    // a missing file (and the first step is put back). The other order would,
    // on a failure in between, leave devices whose default no longer exists:
    // the daemon plays those flat while the app still counts them as EQ on.
    //
    //   1. Every device whose default is this profile gets the neighbour
    //      profile (the one before it in the list) — or no default when this
    //      was the only profile.
    //   2. The file goes to the Trash, so it can be put back.
    //   3. The neighbour is selected. With no profile left, the values on
    //      screen stay as an unsaved "Draft": New Profile saves them.

    /// Name shown in the dropdown when no saved profile is selected.
    static let draftName = "Draft"

    /// The profile that is selected after the selected one is deleted.
    var profileAfterDelete: String? {
        DeviceProfilesFile.replacement(afterDeleting: activeProfileName, in: savedProfiles)
    }

    /// Returns nil on success, or a message for the user.
    @discardableResult
    func deleteActiveProfile() -> String? {
        refreshSavedProfileList()
        guard activeProfileIsSaved else { return "No saved profile is selected." }
        let name = activeProfileName
        let next = profileAfterDelete

        guard let before = editDeviceProfiles({
            DeviceProfilesFile.replacingProfile($0, old: name, with: next ?? "")
        }) else { return "Could not update the device settings. The profile was not deleted." }

        do {
            try FileManager.default.trashItem(
                at: profilesDir.appendingPathComponent("\(name).txt"), resultingItemURL: nil)
        } catch {
            editDeviceProfiles { _ in before }   // put step 1 back
            return "Could not move the profile to the Trash: \(error.localizedDescription)"
        }

        refreshSavedProfileList()
        if let next, loadProfile(named: next) { return nil }
        // No profile left: keep the values on screen as a draft.
        activeProfileName = Self.draftName
        savedProfile = nil
        UserDefaults.standard.removeObject(forKey: Self.lastProfileKey)
        return nil
    }

    // MARK: - FSEvents: live-watch the Profiles/ folder
    //
    // Fires refreshSavedProfileList() whenever the folder contents change.
    // No polling, no manual "reload" button needed — dropping a .txt into
    // the folder makes it appear in the picker within a second.
    private func startWatchingProfilesFolder() {
        // The whole support folder (FSEvents is recursive): Profiles/ for the
        // picker, plus daemon-state.plist and DeviceProfiles.plist so the UI
        // follows the daemon when the output device changes.
        _ = profilesDir   // make sure Profiles/ exists
        let path = supportDir.path as NSString
        let pathsToWatch = [path] as CFArray

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientInfo, _, _, _, _ in
            guard let clientInfo = clientInfo else { return }
            let owner = Unmanaged<AppState>.fromOpaque(clientInfo).takeUnretainedValue()
            // Hop to main so we can mutate @Published safely.
            DispatchQueue.main.async {
                owner.refreshSavedProfileList()
                owner.refreshDeviceState()
            }
        }

        let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            /*latency*/ 0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents |
                                     kFSEventStreamCreateFlagNoDefer)
        )
        if let stream = stream {
            FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
            FSEventStreamStart(stream)
            profilesWatcher = stream
        }
    }

    nonisolated private func stopWatchingProfilesFolder() {
        // Note: FSEventStream cleanup can happen on deinit, which is not
        // main-actor-isolated on newer Swift. Guarded with MainActor.assumeIsolated
        // to satisfy the compiler where the stream lives.
        MainActor.assumeIsolated {
            if let stream = profilesWatcher {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                profilesWatcher = nil
            }
        }
    }

    // MARK: Defaults

    /// 31 log-spaced bands at Peace / Pro-Tools frequencies, all at 0 dB, Q = 4.32.
    /// Used when no profile is loaded so the UI has something to display.
    static func defaultBands() -> [Band] {
        let freqs: [Double] = [20, 25, 32, 40, 50, 63, 80, 101, 127, 160,
                               202, 254, 320, 403, 508, 640, 806, 1016, 1280, 1613,
                               2032, 2560, 3225, 4064, 5120, 6451, 8127, 10240,
                               12902, 16255, 20480]
        return freqs.map { f in
            Band(frequencyHz: f, gainDb: 0, q: 4.32)
        }
    }
}
