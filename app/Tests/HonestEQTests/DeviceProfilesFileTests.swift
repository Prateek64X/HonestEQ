import XCTest
@testable import HonestEQ

/// The Devices panel switch rule (docs/devices-panel-plan.md).
final class DeviceProfilesFileTests: XCTestCase {
    private func entry(_ map: DeviceProfilesFile.Map, _ device: String) -> (String?, Bool?) {
        (map[device]?["profile"] as? String, map[device]?["enabled"] as? Bool)
    }

    func testSwitchAndDefaultRules() {
        var map: DeviceProfilesFile.Map = [
            "Headphones": ["profile": "A", "enabled": true, "note": "keep me"],
            "Speakers":   ["profile": "",  "enabled": false],
        ]
        func on(_ d: String, _ e: Bool, selected: String) {
            map = DeviceProfilesFile.settingEnabled(map, device: d, enabled: e, fallbackProfile: selected)
        }

        // Switch on, device has no default: it takes the selected profile.
        on("Speakers", true, selected: "A")
        XCTAssert(entry(map, "Speakers") == ("A", true))
        // Switch off: the default stays.
        on("Speakers", false, selected: "B")
        XCTAssert(entry(map, "Speakers") == ("A", false))
        // Switch on again while another profile is selected: the default stays.
        on("Speakers", true, selected: "B")
        XCTAssert(entry(map, "Speakers") == ("A", true))

        // Star: the default changes, EQ on/off does not.
        map = DeviceProfilesFile.settingDefault(map, device: "Headphones", profile: "C")
        XCTAssert(entry(map, "Headphones") == ("C", true))
        on("Headphones", false, selected: "A")
        map = DeviceProfilesFile.settingDefault(map, device: "Headphones", profile: "A")
        XCTAssert(entry(map, "Headphones") == ("A", false))
        // Keys this app does not know survive both edits.
        XCTAssertEqual(map["Headphones"]?["note"] as? String, "keep me")

        // One profile can be the default of several devices.
        XCTAssert(entry(map, "Speakers").0 == entry(map, "Headphones").0)

        // A device seen for the first time.
        map = DeviceProfilesFile.settingDefault(map, device: "USB DAC", profile: "B")
        XCTAssert(entry(map, "USB DAC") == ("B", true))
        map = DeviceProfilesFile.settingEnabled([:], device: "New", enabled: false, fallbackProfile: "A")
        XCTAssert(entry(map, "New") == ("", false))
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
        XCTAssert(entry(cleared, "Headphones") == ("", true))
    }
}
