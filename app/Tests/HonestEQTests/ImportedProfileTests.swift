import XCTest
@testable import HonestEQ

/// Reading profile text in both formats, detection, and refusals
/// (docs/paste-profile-plan.md). The daemon's reader is checked with the same
/// samples in dsp/tests/test_biquad.cpp — keep the two in step.
final class ImportedProfileTests: XCTestCase {
    private func values(_ p: ImportedProfile) -> [[Double]] {
        p.profile.bands.map { [$0.frequencyHz, $0.gainDb, $0.q] }
    }

    func testPeaceFormat() {
        let p = ImportedProfile.inspect("""
        Name: Warm Night
        HonestEQ version: 0.1.0
        Date: 2026-12-29
        # made for the couch

        Preamp: -2.5 dB

        Filter 1: ON PK Fc 100 Hz Gain 3 dB Q 4.32
        Filter 2: OFF PK Fc 1000 Hz Gain -1.5 dB Q 1
        """)
        XCTAssertEqual(p.kind, .peace)
        XCTAssertEqual(p.title, "Warm Night")
        XCTAssertNil(p.problem)
        XCTAssertEqual(p.profile.preampDb, -2.5)
        XCTAssertEqual(values(p), [[100, 3, 4.32], [1000, -1.5, 1]])
        XCTAssertFalse(p.profile.bands[1].enabled)
        XCTAssertEqual(p.notes, ["# made for the couch"])
        XCTAssertTrue(p.ignored.isEmpty)
    }

    func testHonestEQFormatWrittenByHand() {
        // Lower case, commas, no ON / type / Fc, units with and without a space.
        let p = ImportedProfile.inspect("""
        name: test profile bass
        preamp: -5.5 db

        band 1: 32 hz, gain 5 db, q 0.71
        Band 2: 64Hz 4dB Q 1.41
        band 3: off 125 hz, gain 2.5 db
        band 4: ls 250 hz gain 1 db q 0.7
        """)
        XCTAssertEqual(p.kind, .honestEQ)
        XCTAssertEqual(p.title, "test profile bass")
        XCTAssertNil(p.problem)
        XCTAssertEqual(p.profile.preampDb, -5.5)
        XCTAssertEqual(values(p), [[32, 5, 0.71], [64, 4, 1.41], [125, 2.5, 1.41], [250, 1, 0.7]])
        XCTAssertEqual(p.profile.bands.map(\.enabled), [true, true, false, true])
        XCTAssertEqual(p.profile.bands.map(\.type), [.peaking, .peaking, .peaking, .lowShelf])
        XCTAssertTrue(p.ignored.isEmpty)
    }

    func testPeaceTypeNamesBandwidthAndUnsupportedLines() {
        // AutoEq-style: no name, LSC/HSC shelves.
        let p = ImportedProfile.inspect("""
        Preamp: -6.2 dB
        Filter 1: ON LSC Fc 105 Hz Gain 6.5 dB Q 0.70
        Filter 2: ON PK Fc 2000 Hz Gain -3 dB BW Oct 1
        Filter 3: ON HSC Fc 10000 Hz Gain -2 dB Q 0.70
        Filter 4: ON XYZ Fc 500 Hz Gain 1 dB Q 1
        Filter 5: ON PK Gain 1 dB Q 1
        Channel: L R
        Include: other.txt
        """)
        XCTAssertEqual(p.kind, .peace)
        XCTAssertNil(p.title)
        XCTAssertNil(p.problem)
        XCTAssertEqual(p.profile.bands.map(\.type), [.lowShelf, .peaking, .highShelf])
        // BW Oct 1 is Q = sqrt(2) / (2 - 1).
        XCTAssertEqual(p.profile.bands[1].q, 2.0.squareRoot(), accuracy: 1e-9)
        // Unknown type, a band with no frequency, and two commands: reported,
        // not turned into bands.
        XCTAssertEqual(p.ignored.count, 4)
    }

    func testOlderNameLineAndCommentedKeys() {
        // The name as a "#" first line (older profiles), and "# Name:".
        XCTAssertEqual(ImportedProfile.inspect("# Old Name\nFilter 1: ON PK Fc 100 Hz Gain 3 dB Q 1").title, "Old Name")
        let both = ImportedProfile.inspect("# a note first\n# Name: New Name\nFilter 1: ON PK Fc 100 Hz Gain 3 dB Q 1")
        XCTAssertEqual(both.title, "New Name")
        XCTAssertEqual(both.notes, ["# a note first"])
        // A commented-out value stays a comment.
        let muted = ImportedProfile.inspect("Name: X\n# Preamp: -9 dB\n# Filter 1: ON PK Fc 50 Hz Gain 9 dB Q 1\nband 1: 100 hz, gain 3 db")
        XCTAssertEqual(muted.profile.preampDb, 0)
        XCTAssertEqual(muted.profile.bands.count, 1)
    }

    func testRefusals() {
        let graphic = ImportedProfile.inspect("GraphicEQ: 20 -1; 100 2; 1000 0")
        XCTAssertNil(graphic.kind)
        XCTAssertTrue(graphic.problem?.contains("GraphicEQ") == true)

        let preset = ImportedProfile.inspect("[General]\nPreAmp=-3\n[Frequencies]\nFrequency1=100")
        XCTAssertNil(preset.kind)
        XCTAssertTrue(preset.problem?.contains(".peace") == true)

        XCTAssertNotNil(ImportedProfile.inspect("hello world").problem)
        XCTAssertNotNil(ImportedProfile.inspect("").problem)
        XCTAssertNotNil(ImportedProfile.inspect("Name: only a name\nPreamp: -3 dB").problem)   // no bands
    }

    /// Import from a file: where the name comes from, and how a name that is
    /// already taken gets a number.
    func testImportNaming() {
        let named = ImportedProfile.inspect("Name: Warm Night\nband 1: 100 hz, gain 3 db")
        XCTAssertEqual(named.title(fileName: "download (3)"), "Warm Night")
        let unnamed = ImportedProfile.inspect("Filter 1: ON PK Fc 100 Hz Gain 3 dB Q 1")
        XCTAssertEqual(unnamed.title(fileName: "ParametricEQ"), "ParametricEQ")

        let taken: Set<String> = ["Warm Night", "Warm Night 2"]
        XCTAssertEqual(ImportedProfile.uniqueTitle("Fresh") { taken.contains($0) }, "Fresh")
        XCTAssertEqual(ImportedProfile.uniqueTitle("Warm Night") { taken.contains($0) }, "Warm Night 3")
    }

    /// The format list, and each format's example: the example must itself be
    /// read as that format (the "..." line is not part of it).
    func testFormatListAndExamples() {
        XCTAssertEqual(ProfileFormat.honestEQ.menuTitle, "HonestEQ profile (.txt)")
        XCTAssertEqual(ProfileFormat.peace.menuTitle, "Peace / Equalizer APO / AutoEq (.txt)")
        for format in ProfileFormat.allCases {
            XCTAssertTrue(format.pasteExample.contains("\n...\n"))
            // The example carries the one shared version, not a typed number.
            XCTAssertTrue(format.pasteExample.contains("HonestEQ version: \(ProfileKeys.appVersion)\n"))
            XCTAssertFalse(format.exampleProfile.contains("..."))
            let p = ImportedProfile.inspect(format.exampleProfile)
            XCTAssertEqual(p.kind, format, format.rawValue)
            XCTAssertEqual(p.title, "My profile")
            XCTAssertEqual(p.profile.preampDb, -2.5)
            XCTAssertEqual(values(p), [[20, 3, 4.32], [25, 2.5, 4.32], [20480, 0.2, 4.32]])
            XCTAssertTrue(p.ignored.isEmpty)
        }
    }

    /// What the app saves is the Peace format, and it reads back the same.
    func testSavedFileIsPeaceFormat() {
        let bands = [Band(type: .lowShelf, frequencyHz: 32, gainDb: 5, q: 0.71),
                     Band(frequencyHz: 64, gainDb: 4, q: 1.41, enabled: false)]
        let saved = Profile(name: "x", preampDb: -5.5, bands: bands)
            .serialize(header: ProfileText.header(name: "Test profile Bass", notes: [], version: "0.1.0"))
        XCTAssertTrue(saved.contains("Filter 1: ON LS Fc 32 Hz Gain 5 dB Q 0.71"))
        XCTAssertTrue(saved.contains("Filter 2: OFF PK Fc 64 Hz Gain 4 dB Q 1.41"))
        let p = ImportedProfile.inspect(saved)
        XCTAssertEqual(p.kind, .peace)
        XCTAssertEqual(p.title, "Test profile Bass")
        XCTAssertEqual(values(p), [[32, 5, 0.71], [64, 4, 1.41]])
        XCTAssertEqual(p.profile.bands.map(\.type), [.lowShelf, .peaking])
    }

    /// Import reads a file through the same checks as a paste.
    func testInspectFile() throws {
        let dir = FileManager.default.temporaryDirectory
        let good = dir.appendingPathComponent("honesteq-test-good.txt")
        let text = "name: From File\nband 1: 100 hz, gain 3 db, q 1.41\n"
        try text.write(to: good, atomically: true, encoding: .utf8)

        let fromFile = ImportedProfile.inspect(fileAt: good)
        let fromPaste = ImportedProfile.inspect(text)
        XCTAssertNil(fromFile.problem)
        XCTAssertEqual(fromFile.kind, fromPaste.kind)
        XCTAssertEqual(fromFile.title, "From File")
        XCTAssertEqual(values(fromFile), values(fromPaste))

        // Not a profile, missing, and too large.
        let bad = dir.appendingPathComponent("honesteq-test-bad.txt")
        try "hello world".write(to: bad, atomically: true, encoding: .utf8)
        XCTAssertEqual(ImportedProfile.inspect(fileAt: bad).problem, ImportedProfile.inspect("hello world").problem)
        XCTAssertNotNil(ImportedProfile.inspect(fileAt: dir.appendingPathComponent("honesteq-no-such-file.txt")).problem)
        let big = dir.appendingPathComponent("honesteq-test-big.txt")
        try String(repeating: "x", count: ImportedProfile.maxFileBytes + 1).write(to: big, atomically: true, encoding: .utf8)
        XCTAssertTrue(ImportedProfile.inspect(fileAt: big).problem?.contains("too large") == true)
    }

    /// A pasted text with typing mistakes: what is read, and what is left out.
    func testTextWithTypingMistakes() {
        let p = ImportedProfile.inspect("""
        Name: My profile Test 2
        HonestEQ version: 0.1.0
        Date: 2026-12-29

        Preamp: -2.5 dB

        Filter 1: 20 Hz gain -3.112a dB Q 4.32b
        sd21 2: ON PK Fc 25 Hz Gain -2.5 dB Q 4.32
        Filter 3: ON PK Fc 16000 Hz Gain 0.6 dB Q 4.32
        """)
        XCTAssertNil(p.problem)
        XCTAssertEqual(p.title, "My profile Test 2")
        XCTAssertEqual(p.profile.preampDb, -2.5)
        // Only the correct line becomes a band.
        XCTAssertEqual(values(p), [[16000, 0.6, 4.32]])
        XCTAssertEqual(p.kind, .peace)
        // Left out and reported: a number with letters stuck to it, and a
        // line that does not start with Filter or Band.
        XCTAssertEqual(p.ignored, ["Filter 1: 20 Hz gain -3.112a dB Q 4.32b",
                                   "sd21 2: ON PK Fc 25 Hz Gain -2.5 dB Q 4.32"])

        // The same rule in each position; a unit stuck to its number is fine.
        func bands(_ line: String) -> Int { ImportedProfile.inspect(line).profile.bands.count }
        XCTAssertEqual(bands("band 1: 64Hz 4dB q 1.41"), 1)
        XCTAssertEqual(bands("band 1: fc 64hz gain 4db q 1.41"), 1)
        XCTAssertEqual(bands("band 1: 64 hz, gain 3.1l2 db"), 0)
        XCTAssertEqual(bands("band 1: 64 hz, gain 4 db, q 4.32b"), 0)
        XCTAssertEqual(bands("band 1: 64x hz, gain 4 db"), 0)
        XCTAssertEqual(bands("band 1: fc 64db, gain 4 db"), 0)        // wrong unit for the value
        let preamp = ImportedProfile.inspect("preamp: -2.5x db\nband 1: 64 hz, gain 4 db")
        XCTAssertEqual(preamp.profile.preampDb, 0)
        XCTAssertEqual(preamp.ignored, ["preamp: -2.5x db"])
        XCTAssertEqual(ImportedProfile.inspect("preamp: -2.5dB\nband 1: 64 hz").profile.preampDb, -2.5)
    }
}
