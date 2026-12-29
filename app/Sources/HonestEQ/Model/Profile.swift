// Profile.swift — a profile in memory, and how it is written to a file.
// Files are written in the Peace / Equalizer APO format. Reading (both
// formats) and the accepted keys are in ProfileFormat.swift; the daemon reads
// the same files with dsp/include/honesteq/PeaceConfig.hpp.

import Foundation

struct Profile: Identifiable {
    let id: UUID
    var name: String
    var preampDb: Double
    var bands: [Band]

    init(id: UUID = UUID(), name: String, preampDb: Double = 0, bands: [Band] = []) {
        self.id = id
        self.name = name
        self.preampDb = preampDb
        self.bands = bands
    }
}

// MARK: - Parse

extension Profile {
    /// Parse a Peace / Equalizer APO config text into a Profile.
    static func parse(text: String, name: String) -> Profile {
        var ignored: [String] = []
        return parse(text: text, name: name, ignored: &ignored)
    }

    /// As above, and `ignored` receives every line that is not a comment and
    /// that HonestEQ cannot use — so an import can tell the user what was
    /// left out. The reading itself is in ProfileText (ProfileFormat.swift),
    /// which accepts both formats.
    static func parse(text: String, name: String, ignored: inout [String]) -> Profile {
        let read = ProfileText.read(text)
        ignored = read.ignored
        return Profile(name: name, preampDb: read.preampDb, bands: read.bands)
    }
}

// MARK: - Serialize

extension Profile {
    /// Write to Equalizer APO / Peace text format. Round-trips with parse().
    /// `header` replaces the default "# name" first line. Save passes the
    /// file's own leading comment block here, so the title and the notes
    /// under it survive a save.
    func serialize(header: String? = nil) -> String {
        var out = ""
        out.append("\(header ?? "# \(name)")\n\n")
        out.append(String(format: "Preamp: %g dB\n\n", preampDb))
        for (i, b) in bands.enumerated() {
            let onoff = b.enabled ? "ON" : "OFF"
            out.append(String(format:
                "Filter %d: %@ %@ Fc %g Hz Gain %g dB Q %g\n",
                i + 1, onoff, b.type.rawValue, b.frequencyHz, b.gainDb, b.q))
        }
        return out
    }
}

// MARK: - Names

extension Profile {
    /// Why `raw` cannot be the name of a new profile, or nil when it can.
    /// The name becomes the file name `Profiles/<name>.txt`, so it must be a
    /// legal file name and must not hide or replace another profile.
    /// `existingFiles` are file names without ".txt"; `existingTitles` are
    /// the names shown in the UI.
    static func nameProblem(_ raw: String, existingFiles: [String],
                            existingTitles: [String]) -> String? {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return "Enter a name." }
        if title.count > 100 { return "The name is too long." }
        let file = fileName(forTitle: title)
        if file.isEmpty { return "The name needs at least one letter or number." }
        // Case-insensitive: the Mac's disk treats "Bass" and "bass" as one file.
        func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        if existingFiles.contains(where: { same($0, file) })
            || existingTitles.contains(where: { same($0, title) }) {
            return "A profile with this name already exists."
        }
        return nil
    }

    /// A safe file name (without ".txt") for a profile title: lower case,
    /// spaces and the path characters / and : become "_", no leading dot.
    ///   "Test 2 %5"  →  "test_2_%5"
    static func fileName(forTitle title: String) -> String {
        var out = ""
        for ch in title.lowercased() {
            let unsafe = ch.isWhitespace || ch == "/" || ch == ":"
                || ch.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
            if !unsafe { out.append(ch) }
            else if !out.isEmpty && out.last != "_" { out.append("_") }
        }
        while out.hasSuffix("_") { out.removeLast() }
        while out.hasPrefix(".") || out.hasPrefix("_") { out.removeFirst() }
        return out
    }

    /// The name shown in the UI: the file's "Name:" line, or for an older
    /// profile its first "# ..." line. nil when it has neither (then the file
    /// name is shown).
    static func title(inText text: String) -> String? {
        ProfileText.read(text).name
    }
}

// MARK: - Draft comparison

extension Profile {
    /// True when the editor's values (the draft) differ from this saved
    /// profile. Cheapest checks first, and it stops at the first difference:
    /// preamp, then the number of bands, then band by band.
    ///
    /// Values are compared at the precision the editor shows (gain 0.1 dB,
    /// frequency 1 Hz, Q 0.01). The sliders are continuous, so dragging one
    /// back to "-2.5" lands on something like -2.4987; it reads the same on
    /// screen, so it counts as the same.
    func differs(fromPreampDb preamp: Double, bands draft: [Band]) -> Bool {
        if !Self.same(preamp, preampDb, decimals: 1) { return true }
        if draft.count != bands.count { return true }
        for (a, b) in zip(draft, bands) {
            if !Self.same(a.gainDb, b.gainDb, decimals: 1)
                || !Self.same(a.frequencyHz, b.frequencyHz, decimals: 0)
                || !Self.same(a.q, b.q, decimals: 2)
                || a.type != b.type
                || a.enabled != b.enabled { return true }
        }
        return false
    }

    private static func same(_ a: Double, _ b: Double, decimals: Int) -> Bool {
        let scale = pow(10.0, Double(decimals))
        return (a * scale).rounded() == (b * scale).rounded()
    }
}
