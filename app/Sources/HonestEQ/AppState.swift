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
    @Published var preampDb: Double = 0.0        // -30...+30
    @Published var wetPercent: Double = 100.0    // 0...100
    @Published var isEqActive: Bool = true

    // MARK: Bands
    @Published var bands: [Band] = []

    // MARK: Profiles
    @Published var activeProfileName: String = "No profile"
    @Published var savedProfiles: [String] = []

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
        loadActiveProfileFromDisk()
        refreshSavedProfileList()
        startWatchingProfilesFolder()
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
        let profile = Profile.parse(text: text, name: "Active")
        self.preampDb = profile.preampDb
        self.bands = profile.bands.isEmpty ? Self.defaultBands() : profile.bands
        // Try to derive name from first `# ...` line.
        if let firstLine = text.split(whereSeparator: \.isNewline).first,
           firstLine.hasPrefix("#") {
            self.activeProfileName = firstLine
                .dropFirst()
                .trimmingCharacters(in: .whitespaces)
        } else {
            self.activeProfileName = "Active profile"
        }
    }

    func refreshSavedProfileList() {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: profilesDir, includingPropertiesForKeys: nil)) ?? []
        savedProfiles = entries
            .filter { $0.pathExtension == "txt" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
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
    func loadProfile(named name: String) {
        let path = profilesDir.appendingPathComponent("\(name).txt")
        guard let text = try? String(contentsOf: path, encoding: .utf8) else {
            print("loadProfile: could not read \(path.path)")
            return
        }
        let profile = Profile.parse(text: text, name: name)
        // Mutate published fields — DaemonBridge picks these up through
        // its Combine subscription and syncs to the daemon.
        self.preampDb = profile.preampDb
        self.bands = profile.bands.isEmpty ? Self.defaultBands() : profile.bands
        self.activeProfileName = name
    }

    // MARK: - Save the current buffer back to the loaded profile
    //
    // Writes the current UI state (bands + preamp — NOT wet% or EQ on/off,
    // which are runtime knobs applied only inside DaemonBridge) to
    // ~/Library/Application Support/HonestEQ/Profiles/<activeProfileName>.txt
    // via atomic .tmp+rename. The result is a clean, reproducible saved
    // profile that will parse back into identical bytes on next load.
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

        // Serialize the CURRENT UI state — not the file on disk. The file
        // on disk (active_profile.txt) has wet%/EQ-off bypass applied by
        // DaemonBridge before writing, which is a runtime effect; the
        // saved named profile should be the clean shape the user sees.
        let profile = Profile(name: name, preampDb: preampDb, bands: bands)
        let text = profile.serialize()

        let destURL = profilesDir.appendingPathComponent("\(name).txt")
        do {
            try text.write(to: destURL, atomically: true, encoding: .utf8)
            // FSEvents will pick up the change and refresh the list, but
            // do it immediately so the UI feels instant.
            refreshSavedProfileList()
            return true
        } catch {
            print("saveActiveProfile: write failed - \(error)")
            return false
        }
    }

    // MARK: Placeholder actions (wired to real logic in a follow-up)

    func createNewProfile() {
        // Follow-up: prompt for name, save empty profile.
        print("createNewProfile()")
    }

    // MARK: - FSEvents: live-watch the Profiles/ folder
    //
    // Fires refreshSavedProfileList() whenever the folder contents change.
    // No polling, no manual "reload" button needed — dropping a .txt into
    // the folder makes it appear in the picker within a second.
    private func startWatchingProfilesFolder() {
        let path = profilesDir.path as NSString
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
