// OutputDevice.swift — the output devices macOS reports right now, and the
// rule for editing DeviceProfiles.plist. Plan: docs/devices-panel-plan.md

import CoreAudio
import Foundation

enum OutputDevices {
    /// UID of the HonestEQ virtual device (driver/HonestEQDriver.c). It is the
    /// thing that does the EQ, so it is never listed as a device to EQ.
    private static let honestEQUID = "HonestEQDevice_UID"
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func string(_ id: AudioObjectID,
                               _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }

    /// Names of the connected devices that have an output stream, sorted.
    /// Names, because the daemon and DeviceProfiles.plist identify a device
    /// by its name.
    static func connectedNames() -> [String] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }

        var names = Set<String>()
        for id in ids {
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr,
                  streamSize > 0,
                  string(id, kAudioDevicePropertyDeviceUID) != honestEQUID,
                  let name = string(id, kAudioObjectPropertyName) else { continue }
            names.insert(name)
        }
        return names.sorted()
    }

    /// Calls `handler` on the main queue each time a device appears or
    /// disappears. The listener lives as long as the app.
    static func onListChange(_ handler: @escaping () -> Void) {
        var addr = address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(system, &addr, DispatchQueue.main) { _, _ in handler() }
    }
}

/// Editing rules for DeviceProfiles.plist, one entry per device:
///     deviceName: { profile, enabled, eqByProfile: { profileName: Bool } }
///
///   profile      the device's DEFAULT profile — the one the daemon applies
///                when the device becomes the output. A device has exactly
///                one; a profile can be the default of many devices.
///   enabled      EQ on or off for the device in its default profile.
///   eqByProfile  EQ on or off for the device in each profile: what the
///                Devices panel shows when that profile is selected.
///
/// The daemon reads only the first two, so every rule here keeps `enabled`
/// equal to the default profile's value in `eqByProfile`. Entries of other
/// devices, and keys this app does not know, are always kept.
enum DeviceProfilesFile {
    typealias Map = [String: [String: Any]]
    static let switchesKey = "eqByProfile"

    /// EQ on or off for a device in `profile`. When the file has no value
    /// (written before profiles had their own switches), the device is on
    /// only in its default profile.
    static func isOn(_ entry: [String: Any]?, in profile: String) -> Bool {
        guard let entry, !profile.isEmpty else { return false }
        if let saved = (entry[switchesKey] as? [String: Bool])?[profile] { return saved }
        return entry["profile"] as? String == profile && entry["enabled"] as? Bool == true
    }

    /// Save, and the star: stores the switches of `profile`. Switching a
    /// device on also makes `profile` its default, so the daemon applies it
    /// when the device is plugged in. Switching it off in its default profile
    /// hands the default to another profile that has it on; when there is
    /// none, the default stays and the device plays without EQ.
    static func saving(_ map: Map, profile: String, switches: [String: Bool]) -> Map {
        var map = map
        for (device, on) in switches {
            var (entry, saved) = split(map[device])
            saved[profile] = on
            if on {
                entry["profile"] = profile
            } else if entry["profile"] as? String == profile,
                      let other = saved.filter({ $0.value }).keys.sorted().first {
                entry["profile"] = other
            }
            map[device] = join(entry, saved)
        }
        return map
    }

    /// A profile was just added: it starts with the switches on the screen.
    /// No device changes its default.
    static func addingProfile(_ map: Map, _ profile: String, onDevices: Set<String>) -> Map {
        var map = map
        for device in Set(map.keys).union(onDevices) {
            let (entry, old) = split(map[device])
            var saved = old
            saved[profile] = onDevices.contains(device)
            map[device] = join(entry, saved)
        }
        return map
    }

    /// A profile is being deleted: every device whose default is `old` gets
    /// `new` instead ("" = no default), and keeps its EQ on if it was on.
    static func replacingProfile(_ map: Map, old: String, with new: String) -> Map {
        var map = map
        for (device, original) in map {
            var (entry, saved) = split(original)
            let wasOn = saved.removeValue(forKey: old) == true
            if entry["profile"] as? String == old {
                entry["profile"] = new
                if wasOn && !new.isEmpty { saved[new] = true }
            }
            map[device] = join(entry, saved)
        }
        return map
    }

    /// An entry and its switches, with the default profile's switch filled in
    /// from `enabled` when the file has none — so it is not lost when the
    /// default moves to another profile.
    private static func split(_ entry: [String: Any]?) -> ([String: Any], [String: Bool]) {
        let entry = entry ?? ["profile": "", "enabled": false]
        var saved = entry[switchesKey] as? [String: Bool] ?? [:]
        if let current = entry["profile"] as? String, !current.isEmpty, saved[current] == nil {
            saved[current] = entry["enabled"] as? Bool ?? false
        }
        return (entry, saved)
    }

    /// The reverse of split(). Sets `enabled` for the daemon.
    private static func join(_ entry: [String: Any], _ saved: [String: Bool]) -> [String: Any] {
        var entry = entry
        entry[switchesKey] = saved
        entry["enabled"] = saved[entry["profile"] as? String ?? ""] ?? false
        return entry
    }

    /// The profile that takes over when `deleted` is removed from `list`: the
    /// one before it, or the one after it when it was first. nil when it was
    /// the only profile.
    static func replacement(afterDeleting deleted: String, in list: [String]) -> String? {
        guard let i = list.firstIndex(of: deleted), list.count > 1 else { return nil }
        return i > 0 ? list[i - 1] : list[1]
    }
}
