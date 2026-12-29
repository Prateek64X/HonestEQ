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

/// Editing rules for DeviceProfiles.plist: { deviceName: { profile, enabled } }.
/// `profile` is the device's DEFAULT profile — the one the daemon applies when
/// the device becomes the output. A device has exactly one; a profile can be
/// the default of many devices. Entries of other devices, and keys this app
/// does not know, are always kept.
enum DeviceProfilesFile {
    typealias Map = [String: [String: Any]]

    /// The star button: `profile` becomes the device's default. EQ on/off is
    /// not touched, except that a device seen for the first time starts on.
    static func settingDefault(_ map: Map, device: String, profile: String) -> Map {
        var map = map
        var entry = map[device] ?? ["enabled": true]
        entry["profile"] = profile
        map[device] = entry
        return map
    }

    /// The switch in the Devices panel: EQ on or off for the device. The
    /// default profile is not touched, except that a device with no default
    /// takes `fallbackProfile` (the selected profile) when switched on.
    static func settingEnabled(_ map: Map, device: String, enabled: Bool,
                               fallbackProfile: String) -> Map {
        var map = map
        var entry = map[device] ?? [:]
        let current = entry["profile"] as? String ?? ""
        entry["profile"] = (enabled && current.isEmpty) ? fallbackProfile : current
        entry["enabled"] = enabled
        map[device] = entry
        return map
    }

    /// A profile is being deleted: every device whose default is `old` gets
    /// `new` instead ("" = no default). EQ on/off is not touched.
    static func replacingProfile(_ map: Map, old: String, with new: String) -> Map {
        var map = map
        for (device, entry) in map where entry["profile"] as? String == old {
            var entry = entry
            entry["profile"] = new
            map[device] = entry
        }
        return map
    }

    /// The profile that takes over when `deleted` is removed from `list`: the
    /// one before it, or the one after it when it was first. nil when it was
    /// the only profile.
    static func replacement(afterDeleting deleted: String, in list: [String]) -> String? {
        guard let i = list.firstIndex(of: deleted), list.count > 1 else { return nil }
        return i > 0 ? list[i - 1] : list[1]
    }
}
