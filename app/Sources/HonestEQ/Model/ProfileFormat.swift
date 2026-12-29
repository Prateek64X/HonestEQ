// ProfileFormat.swift — the one place that says what a profile file looks like.
//
//   ProfileFormat    the two formats HonestEQ reads, as shown in the Paste
//                    dialog and the Import file picker.
//   ProfileKeys      every accepted key, code and unit, and what it means.
//                    To accept a new spelling, add one line to a table here.
//   ProfileText      reads the text of a profile (either format) and writes
//                    the top lines of a saved one.
//   ImportedProfile  what Paste and Import need on top of that: the detected
//                    format, and why a text or a file is not a profile.
//                    Paste calls inspect(text), Import calls inspect(fileAt:);
//                    both end in the same checks.
//
// The daemon has the same rules in C++ (dsp/include/honesteq/PeaceConfig.hpp).
// The two readers must agree; the tests on both sides use the same samples.
//
// Plans: docs/paste-profile-plan.md

import Foundation
import UniformTypeIdentifiers

// MARK: - The formats

/// Both are plain ".txt". HonestEQ always SAVES the Peace format, so every
/// saved profile opens in Peace and Equalizer APO; it READS both.
enum ProfileFormat: String, CaseIterable, Identifiable {
    /// HonestEQ's own short form, easy to type by hand:
    ///     band 1: 32 hz, gain 5 db, q 0.71
    case honestEQ = "HonestEQ profile"
    /// Standard Equalizer APO lines, as Peace and AutoEq write them:
    ///     Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71
    case peace = "Peace / Equalizer APO / AutoEq"
    var id: String { rawValue }

    /// File extension. HonestEQ has no extension of its own: a profile is
    /// plain text, so Peace and Equalizer APO can open it too.
    var fileExtension: String { "txt" }

    /// What the file picker lets the user select for this format.
    var contentTypes: [UTType] { [.plainText] }

    /// Label for a menu of formats, for example "HonestEQ profile (.txt)".
    var menuTitle: String { "\(rawValue) (.\(fileExtension))" }

    /// The prompt in the empty text box of the Paste Profile dialog.
    var pastePrompt: String {
        switch self {
        case .honestEQ: return "Paste a HonestEQ profile. Press Tab to fill"
        case .peace:    return "Paste a Peace / Equalizer APO profile (.\(fileExtension)). Press Tab to fill"
        }
    }

    /// The example as a profile that can be added as it is: without the "..."
    /// line. Tab puts it into the empty text box of the Paste Profile dialog.
    var exampleProfile: String {
        pasteExample.replacingOccurrences(of: "\n...\n", with: "\n")
    }

    /// A short example of the format: the top lines, the first two bands and
    /// the last one. Shown in the empty text box of the Paste Profile dialog.
    /// The "..." line stands for the bands in between; it is not part of the
    /// format.
    var pasteExample: String {
        let top = """
        Name: My profile
        HonestEQ version: \(ProfileKeys.appVersion)
        Date: 2026-12-29

        Preamp: -2.5 dB

        """
        switch self {
        case .honestEQ:
            return top + """

            Band 1: 20 hz, gain 3 db, q 4.32
            Band 2: 25 hz, gain 2.5 db, q 4.32
            ...
            Band 31: 20480 hz, gain 0.2 db, q 4.32
            """
        case .peace:
            return top + """

            Filter 1: ON PK Fc 20 Hz Gain 3 dB Q 4.32
            Filter 2: ON PK Fc 25 Hz Gain 2.5 dB Q 4.32
            ...
            Filter 31: ON PK Fc 20480 Hz Gain 0.2 dB Q 4.32
            """
        }
    }
}

// MARK: - Accepted keys (matching ignores upper and lower case)

enum ProfileKeys {
    /// What a "key: value" line is. The key is the text before the colon,
    /// without a number after it ("Filter 12" → "filter").
    enum Line { case name, version, date, preamp, band }

    static let line: [String: Line] = [
        "name":             .name,       // HonestEQ line, optional
        "honesteq version": .version,    // HonestEQ line, optional
        "date":             .date,       // HonestEQ line, optional
        "preamp":           .preamp,
        "filter":           .band,       // Peace
        "band":             .band,       // HonestEQ
    ]

    /// The band keyword that only HonestEQ's own format uses.
    static let nativeBand = "band"

    static let onOff: [String: Bool] = ["on": true, "off": false]

    /// Filter type codes. The daemon accepts the same ones.
    static let typeCodes: [String: FilterType] = [
        "pk": .peaking,   "peq": .peaking,
        "ls": .lowShelf,  "lsc": .lowShelf,
        "hs": .highShelf, "hsc": .highShelf,
        "lp": .lowPass,   "lpq": .lowPass,
        "hp": .highPass,  "hpq": .highPass,
        "no": .notch,
        "bp": .bandPass,
        "ap": .allPass,
    ]

    /// The values of a band.
    enum Field { case frequency, gain, q, bandwidth }

    /// A value named by a word in front of it: "Fc 32", "gain 5", "q 0.71".
    static let fields: [String: Field] = [
        "fc": .frequency, "f": .frequency, "freq": .frequency, "frequency": .frequency,
        "gain": .gain,
        "q": .q,
        "bw": .bandwidth,                // "BW Oct 1.5": bandwidth in octaves
    ]

    /// A value named by the unit after it: "32 hz", "5 db".
    static let units: [String: Field] = ["hz": .frequency, "db": .gain]

    /// Q of a band that gives none.
    static func defaultQ(for type: FilterType) -> Double {
        (type == .lowShelf || type == .highShelf) ? 0.71 : 1.41
    }

    /// The HonestEQ version: written into saved profiles and shown in the
    /// paste example. Use this everywhere the app needs its version.
    ///
    /// The number itself is defined once, in the VERSION file at the top of
    /// the repository. The build writes it into the app bundle, and this
    /// reads it from there. "dev" = not running from a built bundle (tests,
    /// `swift run`).
    static var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return Bundle.main.bundleIdentifier == "com.honestEQ.app" ? (version ?? "dev") : "dev"
    }
}

// MARK: - Reading and writing profile text

/// What the text of a profile says, in either format.
struct ProfileText {
    var name: String? = nil
    var version: String? = nil
    var date: String? = nil
    /// Comment lines above the first band, without the name line.
    var notes: [String] = []
    var preampDb = 0.0
    var bands: [Band] = []
    /// Lines that are not a comment and that HonestEQ cannot use.
    var ignored: [String] = []
    /// At least one band is written in HonestEQ's short form.
    var usesNativeBands = false

    static func read(_ text: String) -> ProfileText {
        var out = ProfileText()
        // Older HonestEQ profiles have the name as a plain first comment line.
        var oldStyleName: String? = nil
        var isFirstLine = true

        for line in text.split(whereSeparator: \.isNewline) {
            let raw = line.trimmingCharacters(in: .whitespaces)
            if raw.isEmpty { continue }
            let first = isFirstLine
            isFirstLine = false

            if raw.hasPrefix("#") {
                let content = raw.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                // "# Name: …" works like "Name: …". Other keys stay comments:
                // a commented-out "# Preamp: -3 dB" must not change the sound.
                if let (key, value) = keyValue(content), let lineKey = ProfileKeys.line[key],
                   out.setHeader(lineKey, value) { continue }
                guard out.bands.isEmpty else { continue }   // comments between bands are not kept
                if first && !content.isEmpty { oldStyleName = content } else { out.notes.append(raw) }
                continue
            }

            guard let (key, value) = keyValue(raw), let lineKey = ProfileKeys.line[key] else {
                out.ignored.append(raw)
                continue
            }
            if out.setHeader(lineKey, value) { continue }
            switch lineKey {
            case .preamp:
                // "-5.5", "-5.5 dB" or "-5.5dB". Anything else after the
                // number is a typing mistake: the line is left out.
                if let n = number(value), n.rest.isEmpty || ProfileKeys.units[n.rest] == .gain {
                    out.preampDb = n.value
                } else {
                    out.ignored.append(raw)
                }
            case .band:
                if let (band, native) = band(from: value, keyword: key) {
                    out.bands.append(band)
                    if native { out.usesNativeBands = true }
                } else {
                    out.ignored.append(raw)
                }
            case .name, .version, .date:
                break   // an empty "Name:" line
            }
        }

        if let oldStyleName {
            if out.name == nil { out.name = oldStyleName }
            else { out.notes.insert("# \(oldStyleName)", at: 0) }
        }
        return out
    }

    /// The top lines of a saved profile: the three HonestEQ lines, then the notes.
    static func header(name: String, notes: [String],
                       version: String = ProfileKeys.appVersion, date: Date = Date()) -> String {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"   // reads the same in every country
        return (["Name: \(name)", "HonestEQ version: \(version)", "Date: \(day.string(from: date))"]
                + notes).joined(separator: "\n")
    }

    // MARK: Line pieces

    /// Stores a Name / HonestEQ version / Date value. False for other keys
    /// and for an empty value.
    private mutating func setHeader(_ key: ProfileKeys.Line, _ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        switch key {
        case .name:    name = value
        case .version: version = value
        case .date:    date = value
        case .preamp, .band: return false
        }
        return true
    }

    /// "Filter 12: ON PK …" → ("filter", "ON PK …"). nil without a colon.
    private static func keyValue(_ line: String) -> (key: String, value: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].lowercased()
            .trimmingCharacters(in: CharacterSet.decimalDigits.union(.whitespaces))
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    /// The number a token starts with, and what follows it: "32hz" → (32, "hz").
    private static func number(_ token: String) -> (value: Double, rest: String)? {
        let scanner = Scanner(string: token.replacingOccurrences(of: "−", with: "-"))
        scanner.charactersToBeSkipped = .whitespaces
        guard let value = scanner.scanDouble(), value.isFinite else { return nil }
        let rest = String(scanner.string[scanner.currentIndex...])
            .trimmingCharacters(in: .whitespaces).lowercased()
        return (value, rest)
    }

    /// One band, from the text after the colon. Accepts both forms:
    ///   Peace     ON PK Fc 32 Hz Gain 5 dB Q 0.71
    ///   HonestEQ  32 hz, gain 5 db, q 0.71        (on, peaking)
    /// nil when there is no frequency, when the line names a filter type
    /// HonestEQ does not have, or when a number has letters stuck to it that
    /// are not its unit ("4.32b", "3.1l2"). The whole line is then left out
    /// and reported: reading "3.1l2" as 3.1 would hide a typing mistake.
    /// "64Hz" and "4dB" are fine.
    private static func band(from value: String, keyword: String) -> (Band, native: Bool)? {
        var tokens = value.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" })
            .map { $0.lowercased() }
        var native = keyword == ProfileKeys.nativeBand
        var enabled = true
        var type = FilterType.peaking

        func startsValue(_ token: String) -> Bool {
            ProfileKeys.fields[token] != nil || number(token) != nil
        }
        if let first = tokens.first, let on = ProfileKeys.onOff[first] {
            enabled = on
            tokens.removeFirst()
        } else {
            native = true                       // Peace always writes ON or OFF
        }
        if let code = tokens.first, let known = ProfileKeys.typeCodes[code] {
            type = known
            tokens.removeFirst()
        } else if let next = tokens.first, startsValue(next) {
            native = true                       // no type code: a peaking band
        } else {
            return nil                          // a type HonestEQ does not have
        }

        var frequency: Double? = nil
        var gain = 0.0
        var q: Double? = nil
        func set(_ field: ProfileKeys.Field, _ v: Double) {
            switch field {
            case .frequency: frequency = v
            case .gain:      gain = v
            case .q:         q = v
            case .bandwidth:                    // octaves → Q
                if v > 0 { let p = pow(2.0, v); q = sqrt(p) / (p - 1) }
            }
        }

        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            if let field = ProfileKeys.fields[token] {
                // "fc 32 hz", "gain 5 db", "q 0.71", "bw oct 1.5"
                var j = i + 1
                if field == .bandwidth, j < tokens.count, tokens[j] == "oct" { j += 1 }
                if j < tokens.count, let n = number(tokens[j]) {
                    // After the number: nothing, or the unit of this value.
                    guard n.rest.isEmpty || ProfileKeys.units[n.rest] == field else { return nil }
                    set(field, n.value)
                    i = j + 1
                    if n.rest.isEmpty, i < tokens.count, ProfileKeys.units[tokens[i]] != nil { i += 1 }
                    continue
                }
            } else if let n = number(token) {
                // "32 hz" or "32hz": the unit says what the number is.
                if let field = ProfileKeys.units[n.rest] {
                    set(field, n.value); i += 1; continue
                }
                if n.rest.isEmpty, i + 1 < tokens.count, let field = ProfileKeys.units[tokens[i + 1]] {
                    set(field, n.value); i += 2; continue
                }
                if !n.rest.isEmpty { return nil }   // "3.1l2": not a number, not a unit
            }
            i += 1
        }

        guard let frequency, frequency > 0 else { return nil }
        return (Band(type: type, frequencyHz: frequency, gainDb: gain,
                     q: q ?? ProfileKeys.defaultQ(for: type), enabled: enabled), native)
    }
}

// MARK: - Text from a paste or a file

struct ImportedProfile {
    /// Detected format; nil when the text is not a profile.
    let kind: ProfileFormat?
    /// Name from the text, if it has one.
    let title: String?
    /// Preamp and bands that were read.
    let profile: Profile
    /// Comment lines at the top of the text, kept as notes.
    let notes: [String]
    /// Lines that were not understood and are left out.
    let ignored: [String]
    /// Why the text cannot be added, or nil when it can.
    let problem: String?

    static func inspect(_ text: String) -> ImportedProfile {
        let read = ProfileText.read(text)

        var problem: String? = nil
        if read.bands.isEmpty {
            let lower = read.ignored.map { $0.lowercased() }
            if lower.contains(where: { $0.hasPrefix("graphiceq") }) {
                problem = "This is a GraphicEQ config. HonestEQ uses parametric bands, so it needs Filter or Band lines."
            } else if lower.contains(where: { $0.hasPrefix("[") && $0.hasSuffix("]") }) {
                problem = "This looks like a Peace preset file (.peace), which is not supported. Paste the Equalizer APO text instead."
            } else {
                problem = "No profile found. It needs lines like: band 1: 100 hz, gain 3 db, q 1.41"
            }
        }
        let kind: ProfileFormat? = problem != nil ? nil : (read.usesNativeBands ? .honestEQ : .peace)
        return ImportedProfile(kind: kind, title: read.name,
                               profile: Profile(name: read.name ?? "", preampDb: read.preampDb, bands: read.bands),
                               notes: read.notes, ignored: read.ignored, problem: problem)
    }

    /// The same checks for a file chosen in Import, after the two that only
    /// a file needs: it must be small, and it must be text.
    static func inspect(fileAt url: URL) -> ImportedProfile {
        func refused(_ problem: String) -> ImportedProfile {
            ImportedProfile(kind: nil, title: nil, profile: Profile(name: ""),
                            notes: [], ignored: [], problem: problem)
        }
        // A profile is a few kB of text. Refuse anything large before reading it.
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxFileBytes else {
            return refused("“\(url.lastPathComponent)” is too large to be a profile.")
        }
        var encoding = String.Encoding.utf8
        guard let text = (try? String(contentsOf: url, usedEncoding: &encoding))
                      ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            return refused("“\(url.lastPathComponent)” could not be read as text.")
        }
        return inspect(text)
    }

    /// Largest file Import reads.
    static let maxFileBytes = 1_000_000

    /// The name for a profile read from a file: its Name line, otherwise the
    /// file name without its extension.
    func title(fileName: String) -> String { title ?? fileName }

    /// `base`, or "base 2", "base 3", … — the first one `isTaken` accepts.
    /// Import never asks for a name, so it must not collide with a profile
    /// that is already there.
    static func uniqueTitle(_ base: String, isTaken: (String) -> Bool) -> String {
        if !isTaken(base) { return base }
        var n = 2
        while isTaken("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
}
