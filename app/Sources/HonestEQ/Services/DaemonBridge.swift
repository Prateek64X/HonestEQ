// DaemonBridge.swift
//
// The single service that connects the SwiftUI AppState to the running
// C audio daemon (`honesteq-daemon`, launchd-managed).
//
// Communication is 100% file-based + one signal — no XPC, no sockets, no
// shared memory. The contract, agreed on both sides:
//
//   ~/Library/Application Support/HonestEQ/
//     active_profile.txt    ← this app writes here; daemon reads on SIGHUP
//
//   SIGHUP → honesteq-daemon process (via pkill)
//
// Flow (auto — user does nothing to trigger it):
//   1. User drags a slider / toggles EQ / picks a profile
//   2. AppState publishes the change (@Published)
//   3. DaemonBridge captures a snapshot via Combine
//   4. Debounced 150 ms so slider drags don't hammer the disk
//   5. Snapshot serialized to Peace / Equalizer APO format
//   6. Written atomically (String.write atomically:true does .tmp + rename)
//   7. SIGHUP sent to honesteq-daemon
//   8. Daemon's hot-swap fires within ~100 ms — audio changes
//
// Total slider-drag-to-audio latency: ~250-350 ms. Feels instant.
//
// Design principles:
//   - Zero code coupling with the C daemon. All communication via file
//     conventions in a shared directory. Either process can be replaced.
//   - Bypass semantics: isEqActive=false OR wetPercent=0 writes a flat
//     profile (all bands 0 dB, preamp 0) so the daemon transparently
//     passes audio through the biquad chain as identity.
//   - Wet/dry: gains scaled linearly by wetPercent/100 before writing.

import Foundation
import Combine
import SwiftUI

@MainActor
final class DaemonBridge: ObservableObject {

    // MARK: - Paths (must match the daemon's expectations)
    //
    // Static so the background write path can reach it without touching
    // the @MainActor instance — otherwise Swift 6 concurrency complains
    // about cross-actor property access from the write queue.

    nonisolated private static let activeProfilePath: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/HonestEQ")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("active_profile.txt")
    }()

    // MARK: - Debounce plumbing

    /// A snapshot of the AppState fields that go into active_profile.txt.
    /// Equatable so `.removeDuplicates()` can drop no-op updates
    /// (e.g. a slider release firing a final identical value).
    private struct Snapshot: Equatable {
        var preampDb: Double
        var wetPercent: Double
        var isEqActive: Bool
        /// Current output device is set to EQ off: write flat, like bypass.
        var deviceBypassed: Bool
        var bands: [Band]
        var profileName: String
    }

    /// Bursty state changes funnel into this subject; the debounce fires
    /// exactly one write per 150 ms quiet period.
    private let snapshots = PassthroughSubject<Snapshot, Never>()

    private var cancellables = Set<AnyCancellable>()
    /// Serial background queue so writes never block the main thread and
    /// two writes never interleave. File I/O + Process.run for pkill both
    /// belong here.
    private let writeQueue = DispatchQueue(label: "com.honesteq.daemon-bridge.write",
                                           qos: .utility)

    /// Publicly observable status for the UI (small footprint — the bridge
    /// stays cheap for views that want to bind to it).
    @Published private(set) var lastWriteAt: Date? = nil
    @Published private(set) var lastError: String? = nil

    init() {
        snapshots
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] snap in
                guard let self = self else { return }
                self.writeQueue.async { [weak self] in
                    // Static call — the write path is intentionally
                    // nonisolated so it can run on our background queue
                    // without hopping back to the main actor.
                    let result = Self.writeAndSignalOnBackground(snap)
                    Task { @MainActor [weak self] in
                        switch result {
                        case .success:
                            self?.lastWriteAt = Date()
                            self?.lastError = nil
                        case .failure(let err):
                            self?.lastError = "Write failed: \(err.localizedDescription)"
                        }
                    }
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Auto-binding to AppState

    /// Called once at app startup. Subscribes to every state field the
    /// daemon cares about; any future change flows through automatically.
    /// Views and other subsystems never touch the bridge directly — they
    /// just mutate AppState and the wire-up handles the rest.
    func bind(to state: AppState) {
        // CombineLatest across the five bridge-relevant fields. Any change
        // to any of them fires a snapshot; the pipeline downstream debounces
        // and dedupes.
        let coreFields = Publishers.CombineLatest4(
            state.$preampDb,
            state.$wetPercent,
            state.$isEqActive,
            state.$bands
        )
        coreFields
            .combineLatest(state.$activeProfileName, state.$deviceBypassed)
            .map { core, name, bypassed -> Snapshot in
                Snapshot(
                    preampDb: core.0,
                    wetPercent: core.1,
                    isEqActive: core.2,
                    deviceBypassed: bypassed,
                    bands: core.3,
                    profileName: name
                )
            }
            .sink { [weak self] snap in
                self?.snapshots.send(snap)
            }
            .store(in: &cancellables)
    }

    // MARK: - Write + signal (background thread, nonisolated)

    /// nonisolated + static so it runs on our background queue without
    /// any @MainActor hop. Serializes, writes atomically, and pkill-
    /// SIGHUPs the daemon. Everything it touches is either function-local
    /// or Sendable (Snapshot is a value type with only value fields).
    nonisolated private static func writeAndSignalOnBackground(_ snap: Snapshot) -> Result<Void, Error> {
        let text = serialize(snap)
        do {
            // atomically: true → Foundation writes to a temp file and
            // performs an atomic rename. Same guarantee as the C daemon's
            // own .tmp + rename pattern.
            try text.write(to: activeProfilePath, atomically: true, encoding: .utf8)
        } catch {
            return .failure(error)
        }
        sendSIGHUPToDaemon()
        return .success(())
    }

    /// Turn a Snapshot into Peace / Equalizer APO text.
    ///
    /// Bypass semantics:
    ///   - isEqActive == false → all bands 0 dB, preamp 0 (identity chain)
    ///   - deviceBypassed      → same; the device is set to EQ off, so the
    ///     profile shown in the UI must not reach it
    ///   - wetPercent          → linear scale on preamp AND every band gain
    ///     (100% = as-written; 0% = flat; 50% = half strength)
    nonisolated private static func serialize(_ snap: Snapshot) -> String {
        let wet = max(0, min(1.5, snap.wetPercent / 100.0))
        let effectivePreamp: Double
        let effectiveBands: [Band]

        if !snap.isEqActive || snap.deviceBypassed || wet == 0 {
            effectivePreamp = 0
            effectiveBands = snap.bands.map { band in
                var b = band
                b.gainDb = 0
                return b
            }
        } else {
            effectivePreamp = snap.preampDb * wet
            effectiveBands = snap.bands.map { band in
                var b = band
                b.gainDb = band.gainDb * wet
                return b
            }
        }

        let profile = Profile(
            name: snap.profileName,
            preampDb: effectivePreamp,
            bands: effectiveBands
        )
        return profile.serialize()
    }

    nonisolated private static func sendSIGHUPToDaemon() {
        let task = Process()
        task.launchPath = "/usr/bin/pkill"
        task.arguments = ["-HUP", "honesteq-daemon"]
        // Suppress stdout/stderr; pkill prints nothing on success anyway,
        // but under launchd we don't want unexpected output ending up
        // in random logs.
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            // Daemon may legitimately not be running yet — swallow.
        }
    }
}
