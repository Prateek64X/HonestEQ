import XCTest
@testable import HonestEQ

/// The Devices panel switch rule (docs/devices-panel-plan.md).
final class DeviceProfilesFileTests: XCTestCase {
    private func entry(_ map: DeviceProfilesFile.Map, _ device: String) -> (String?, Bool?) {
        (map[device]?["profile"] as? String, map[device]?["enabled"] as? Bool)
    }

    func testSwitchesPerProfile() {
        // A file from before profiles had their own switches: a device is on
        // only in its default profile.
        var map: DeviceProfilesFile.Map = [
            "Headphones": ["profile": "p1", "enabled": true, "note": "keep me"],
            "Speakers":   ["profile": "p1", "enabled": true],
        ]
        func on(_ device: String, _ profile: String) -> Bool {
            DeviceProfilesFile.isOn(map[device], in: profile)
        }
        func save(_ profile: String, _ switches: [String: Bool]) {
            map = DeviceProfilesFile.saving(map, profile: profile, switches: switches)
        }
        XCTAssertTrue(on("Speakers", "p1"))
        XCTAssertFalse(on("Speakers", "p2"))
        XCTAssertFalse(on("Unknown", "p1"))

        // Speakers on in p2: p2 is what the daemon applies for them now. The
        // headphones keep p1, and p1 keeps its own switches.
        save("p2", ["Speakers": true])
        XCTAssert(entry(map, "Speakers") == ("p2", true))
        XCTAssert(entry(map, "Headphones") == ("p1", true))
        XCTAssertTrue(on("Speakers", "p1"))
        XCTAssertFalse(on("Headphones", "p2"))

        // Off in a profile that is not the default: the daemon's part stays.
        save("p1", ["Speakers": false])
        XCTAssert(entry(map, "Speakers") == ("p2", true))
        XCTAssertFalse(on("Speakers", "p1"))

        // Off in the default profile: another profile that has it on takes over.
        save("p3", ["Speakers": true])
        save("p3", ["Speakers": false])
        XCTAssert(entry(map, "Speakers") == ("p2", true))
        // None left: the default stays, with EQ off.
        save("p2", ["Speakers": false])
        XCTAssert(entry(map, "Speakers") == ("p2", false))

        // A device seen for the first time, and keys this app does not know.
        save("p1", ["USB DAC": true, "Headphones": false])
        XCTAssert(entry(map, "USB DAC") == ("p1", true))
        XCTAssertEqual(map["Headphones"]?["note"] as? String, "keep me")
    }

    /// A new profile takes the switches on the screen; defaults do not move.
    func testAddedProfileTakesSwitches() {
        let map = DeviceProfilesFile.addingProfile([
            "Headphones": ["profile": "p1", "enabled": true],
            "Speakers":   ["profile": "p1", "enabled": true],
        ], "new", onDevices: ["Headphones"])
        XCTAssertTrue(DeviceProfilesFile.isOn(map["Headphones"], in: "new"))
        XCTAssertFalse(DeviceProfilesFile.isOn(map["Speakers"], in: "new"))
        XCTAssert(entry(map, "Headphones") == ("p1", true))
        XCTAssert(entry(map, "Speakers") == ("p1", true))
    }

    /// Reads the real device list of this Mac: the Core Audio calls must not
    /// crash, and the HonestEQ virtual device must be left out.
    func testConnectedDevicesLeaveOutHonestEQ() {
        let names = OutputDevices.connectedNames()
        print("connected output devices:", names)
        XCTAssertFalse(names.isEmpty)
        XCTAssertFalse(names.contains { $0.hasPrefix("HonestEQ") })
    }

    /// Rules for the name typed in the New Profile prompt, and the file
    /// name made from it.
    func testProfileNameAndFileName() {
        XCTAssertEqual(Profile.fileName(forTitle: "Test 2 %5"), "test_2_%5")
        XCTAssertEqual(Profile.fileName(forTitle: "  Balanced   Bass Boost "), "balanced_bass_boost")
        XCTAssertEqual(Profile.fileName(forTitle: "AC/DC: live"), "ac_dc_live")
        XCTAssertEqual(Profile.fileName(forTitle: "..hidden"), "hidden")
        XCTAssertEqual(Profile.fileName(forTitle: "Sony WH-CH720N — Neutral (v4)"), "sony_wh-ch720n_—_neutral_(v4)")
        XCTAssertEqual(Profile.fileName(forTitle: " / : "), "")

        let files = ["sony_ch720n_neutral", "balanced_bass_boost"]
        let titles = ["Sony CH-720N Neutral", "Balanced Bass Boost"]
        func problem(_ raw: String) -> String? {
            Profile.nameProblem(raw, existingFiles: files, existingTitles: titles)
        }
        XCTAssertNil(problem("Warm"))
        XCTAssertNil(problem("Test 2 %5"))
        XCTAssertNil(problem("AC/DC: live"))                 // title keeps / and :
        XCTAssertNotNil(problem(""))
        XCTAssertNotNil(problem("   "))
        XCTAssertNotNil(problem(" / : "))                    // nothing left for a file name
        XCTAssertNotNil(problem("balanced bass boost"))      // same title, other case
        XCTAssertNotNil(problem("Balanced  Bass  Boost"))    // same file name
        XCTAssertNotNil(problem("SONY_CH720N_NEUTRAL"))      // same file name
        XCTAssertNotNil(problem(String(repeating: "x", count: 101)))
    }

    /// The name shown in the UI, and Save keeping the name and the notes.
    func testNameAndNotesSurviveSave() {
        // An older HonestEQ profile: the name is the first comment line.
        let file = """
        # Sony WH-CH720N — Neutral Sennheiser (FINAL v4)
        #
        # Notes about the tuning.

        Preamp: -2.5 dB

        Filter 1: ON PK Fc 100 Hz Gain 3 dB Q 4.32
        # a note between the filters is not kept
        Filter 2: ON PK Fc 200 Hz Gain 1 dB Q 4.32
        """
        XCTAssertEqual(Profile.title(inText: file), "Sony WH-CH720N — Neutral Sennheiser (FINAL v4)")
        XCTAssertNil(Profile.title(inText: "Preamp: 0 dB\n# late comment"))
        XCTAssertNil(Profile.title(inText: ""))

        let old = ProfileText.read(file)
        XCTAssertEqual(old.notes, ["#", "# Notes about the tuning."])

        // Saved again: the three HonestEQ lines, then the notes, then values.
        let day = Date(timeIntervalSince1970: 1_798_502_400)   // 2026-12-29 UTC
        let header = ProfileText.header(name: old.name!, notes: old.notes, version: "0.1.0", date: day)
        XCTAssertTrue(header.hasPrefix("Name: Sony WH-CH720N — Neutral Sennheiser (FINAL v4)\nHonestEQ version: 0.1.0\nDate: 2026-12-"))
        XCTAssertTrue(header.hasSuffix("#\n# Notes about the tuning."))

        let saved = Profile(name: "sony", preampDb: -3, bands: [Band(frequencyHz: 100, gainDb: 2)])
            .serialize(header: header)
        let again = ProfileText.read(saved)
        XCTAssertEqual(again.name, old.name)
        XCTAssertEqual(again.version, "0.1.0")
        XCTAssertEqual(again.notes, old.notes)          // saving twice does not pile notes up
        XCTAssertEqual(again.preampDb, -3)
        XCTAssertEqual(again.bands.count, 1)
        XCTAssertTrue(again.ignored.isEmpty)            // Name/version/Date are not "unknown lines"
    }

    /// "Draft changed" flag: compared with the saved profile, and cleared
    /// again when the values come back.
    func testDraftComparison() {
        let saved = Profile(name: "P", preampDb: -2.5, bands: [
            Band(frequencyHz: 100, gainDb: 3, q: 4.32),
            Band(frequencyHz: 1000, gainDb: -1.5, q: 1.0),
        ])
        // Same values in new Band objects (as after reading the file again).
        var draft = saved.bands.map { Band(frequencyHz: $0.frequencyHz, gainDb: $0.gainDb, q: $0.q) }
        XCTAssertFalse(saved.differs(fromPreampDb: -2.5, bands: draft))

        // Preamp away and back.
        XCTAssertTrue(saved.differs(fromPreampDb: -3.5, bands: draft))
        XCTAssertFalse(saved.differs(fromPreampDb: -2.5, bands: draft))
        // A slider dragged back lands near the value, and reads the same.
        XCTAssertFalse(saved.differs(fromPreampDb: -2.4987, bands: draft))

        // Each band field, away and back.
        draft[1].gainDb = -1.6;   XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: draft))
        draft[1].gainDb = -1.5;   XCTAssertFalse(saved.differs(fromPreampDb: -2.5, bands: draft))
        draft[0].frequencyHz = 101; XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: draft))
        draft[0].frequencyHz = 100
        draft[0].q = 4.33;        XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: draft))
        draft[0].q = 4.32
        draft[0].enabled = false; XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: draft))
        draft[0].enabled = true
        XCTAssertFalse(saved.differs(fromPreampDb: -2.5, bands: draft))

        // Band added or removed.
        XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: draft + [Band()]))
        XCTAssertTrue(saved.differs(fromPreampDb: -2.5, bands: Array(draft.dropLast())))
    }

    /// Deleting a profile: which profile takes over, and what happens to the
    /// devices that had it as their default.
    func testDeleteRules() {
        let list = ["p1", "p2", "p3"]
        XCTAssertEqual(DeviceProfilesFile.replacement(afterDeleting: "p2", in: list), "p1")   // the one before
        XCTAssertEqual(DeviceProfilesFile.replacement(afterDeleting: "p3", in: list), "p2")
        XCTAssertEqual(DeviceProfilesFile.replacement(afterDeleting: "p1", in: list), "p2")   // first: the next
        XCTAssertNil(DeviceProfilesFile.replacement(afterDeleting: "p1", in: ["p1"]))         // only one
        XCTAssertNil(DeviceProfilesFile.replacement(afterDeleting: "gone", in: list))

        let map: DeviceProfilesFile.Map = [
            "Headphones": ["profile": "p2", "enabled": true, "note": "keep me"],
            "Speakers":   ["profile": "p2", "enabled": false],
            "USB DAC":    ["profile": "p3", "enabled": true],
        ]
        let moved = DeviceProfilesFile.replacingProfile(map, old: "p2", with: "p1")
        XCTAssert(entry(moved, "Headphones") == ("p1", true))
        XCTAssert(entry(moved, "Speakers") == ("p1", false))      // EQ on/off untouched
        XCTAssert(entry(moved, "USB DAC") == ("p3", true))        // other profile untouched
        XCTAssertEqual(moved["Headphones"]?["note"] as? String, "keep me")

        // Last profile deleted: the devices have no default.
        let cleared = DeviceProfilesFile.replacingProfile(map, old: "p2", with: "")
        XCTAssert(entry(cleared, "Headphones") == ("", false))
    }
}
