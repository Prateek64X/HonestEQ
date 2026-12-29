// HonestEQ — PeaceConfig.hpp
//
// Reader for profile files, in two formats:
//   Peace / Equalizer APO
//     - "Preamp: <signed> dB"
//     - "Filter [N]: ON|OFF <TYPE> Fc <num> Hz  Gain <signed> dB  Q <num>"
//   HonestEQ (short, for writing by hand)
//     - "band [N]: <num> hz, gain <signed> db, q <num>"
//   - Upper and lower case do not matter. Commas, spaces and tabs separate.
//   - Lines that don't match are silently ignored (Equalizer APO convention).
//   - The app reads the same files with the same rules
//     (app/Sources/HonestEQ/Model/ProfileFormat.swift).
//
// Reference grammar: https://sourceforge.net/p/equalizerapo/wiki/Configuration%20reference/

#pragma once

#include "BiquadChain.hpp"

#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace honesteq {

struct Profile {
    double preampDb = 0.0;
    std::vector<BandSpec> bands;
};

namespace detail {

inline std::string lower(std::string s) {
    for (auto& c : s) c = (char)std::tolower((unsigned char)c);
    return s;
}

inline std::string trim(std::string s) {
    while (!s.empty() && std::isspace((unsigned char)s.front())) s.erase(s.begin());
    while (!s.empty() && std::isspace((unsigned char)s.back())) s.pop_back();
    return s;
}

// The accepted keys, codes and units. The app has the same tables in
// app/Sources/HonestEQ/Model/ProfileFormat.swift (ProfileKeys). The two
// readers must agree: when a spelling is added in one, add it in the other,
// and add it to the shared samples in the tests of both.

enum class Field { None, Frequency, Gain, Q, Bandwidth };

// A value named by a word in front of it: "Fc 32", "gain 5", "q 0.71".
inline Field fieldFromKey(const std::string& t) {
    if (t == "fc" || t == "f" || t == "freq" || t == "frequency") return Field::Frequency;
    if (t == "gain") return Field::Gain;
    if (t == "q")    return Field::Q;
    if (t == "bw")   return Field::Bandwidth;   // "BW Oct 1.5": octaves
    return Field::None;
}

// A value named by the unit after it: "32 hz", "5 db".
inline Field fieldFromUnit(const std::string& t) {
    if (t == "hz") return Field::Frequency;
    if (t == "db") return Field::Gain;
    return Field::None;
}

inline bool typeFromCode(const std::string& t, BiquadType& out) {
    if      (t == "pk" || t == "peq") out = BiquadType::PeakingEQ;
    else if (t == "ls" || t == "lsc") out = BiquadType::LowShelf;
    else if (t == "hs" || t == "hsc") out = BiquadType::HighShelf;
    else if (t == "lp" || t == "lpq") out = BiquadType::LowPass;
    else if (t == "hp" || t == "hpq") out = BiquadType::HighPass;
    else if (t == "no")               out = BiquadType::Notch;
    else if (t == "bp")               out = BiquadType::BandPass;
    else if (t == "ap")               out = BiquadType::AllPass;
    else return false;
    return true;
}

// Q of a band that gives none.
inline double defaultQ(BiquadType type) {
    return (type == BiquadType::LowShelf || type == BiquadType::HighShelf) ? 0.71 : 1.41;
}

// "Filter 12: ON PK ..." -> key "filter", value "ON PK ...". The key is the
// text before the colon, lower case, without a number. False without a colon.
inline bool splitKeyValue(const std::string& line, std::string& key, std::string& value) {
    const std::size_t colon = line.find(':');
    if (colon == std::string::npos) return false;
    key = lower(line.substr(0, colon));
    auto droppable = [](char c) {
        return std::isspace((unsigned char)c) || std::isdigit((unsigned char)c);
    };
    while (!key.empty() && droppable(key.back()))  key.pop_back();
    while (!key.empty() && droppable(key.front())) key.erase(key.begin());
    value = trim(line.substr(colon + 1));
    return true;
}

// Lower-case words of a band, split at spaces, tabs, commas and semicolons.
inline std::vector<std::string> bandTokens(const std::string& value) {
    std::vector<std::string> tokens;
    std::string current;
    for (char c : value) {
        if (std::isspace((unsigned char)c) || c == ',' || c == ';') {
            if (!current.empty()) { tokens.push_back(current); current.clear(); }
        } else {
            current.push_back((char)std::tolower((unsigned char)c));
        }
    }
    if (!current.empty()) tokens.push_back(current);
    return tokens;
}

// The number a token starts with, and what follows it: "32hz" -> 32, "hz".
inline bool leadingNumber(std::string token, double& value, std::string& rest) {
    token = trim(token);
    if (token.compare(0, 3, "\xE2\x88\x92") == 0) token = "-" + token.substr(3);   // typographic minus
    // Only plain decimal numbers: strtod would also take "inf", "nan" and hex.
    if (token.empty()) return false;
    const char first = token[0];
    if (!(std::isdigit((unsigned char)first) || first == '-' || first == '+' || first == '.')) return false;
    if (token.size() > 1 && first == '0' && (token[1] == 'x' || token[1] == 'X')) return false;
    char* end = nullptr;
    const double v = std::strtod(token.c_str(), &end);
    if (end == token.c_str() || !std::isfinite(v)) return false;
    value = v;
    rest = lower(trim(std::string(end)));
    return true;
}

// One band, from the text after the colon. Accepts both forms:
//   Peace     ON PK Fc 32 Hz Gain 5 dB Q 0.71
//   HonestEQ  32 hz, gain 5 db, q 0.71        (on, peaking)
// False when there is no frequency, when the line names a filter type that
// HonestEQ does not have, or when a number has letters stuck to it that are
// not its unit ("4.32b", "3.1l2"). "64Hz" and "4dB" are fine.
inline bool parseBandValue(const std::string& value, BandSpec& out) {
    const std::vector<std::string> tokens = bandTokens(value);
    std::size_t i = 0;
    double number = 0.0;
    std::string rest;

    out.enabled = true;
    if (i < tokens.size() && (tokens[i] == "on" || tokens[i] == "off")) {
        out.enabled = (tokens[i] == "on");
        ++i;
    }
    out.type = BiquadType::PeakingEQ;
    if (i < tokens.size() && typeFromCode(tokens[i], out.type)) {
        ++i;
    } else if (i < tokens.size() &&
               (fieldFromKey(tokens[i]) != Field::None || leadingNumber(tokens[i], number, rest))) {
        // No type code: a peaking band.
    } else {
        return false;   // a type HonestEQ does not have, or nothing at all
    }

    bool gotFrequency = false, gotQ = false;
    out.gainDb = 0.0;
    auto set = [&](Field field, double v) {
        switch (field) {
            case Field::Frequency: out.frequencyHz = v; gotFrequency = true; break;
            case Field::Gain:      out.gainDb = v; break;
            case Field::Q:         out.q = v; gotQ = true; break;
            case Field::Bandwidth:   // octaves -> Q
                if (v > 0) { const double p = std::pow(2.0, v); out.q = std::sqrt(p) / (p - 1.0); gotQ = true; }
                break;
            case Field::None: break;
        }
    };

    while (i < tokens.size()) {
        const Field named = fieldFromKey(tokens[i]);
        if (named != Field::None) {
            // "fc 32 hz", "gain 5 db", "q 0.71", "bw oct 1.5"
            std::size_t j = i + 1;
            if (named == Field::Bandwidth && j < tokens.size() && tokens[j] == "oct") ++j;
            if (j < tokens.size() && leadingNumber(tokens[j], number, rest)) {
                // After the number: nothing, or the unit of this value.
                if (!rest.empty() && fieldFromUnit(rest) != named) return false;
                set(named, number);
                i = j + 1;
                if (rest.empty() && i < tokens.size() && fieldFromUnit(tokens[i]) != Field::None) ++i;
                continue;
            }
        } else if (leadingNumber(tokens[i], number, rest)) {
            // "32 hz" or "32hz": the unit says what the number is.
            if (fieldFromUnit(rest) != Field::None) {
                set(fieldFromUnit(rest), number); ++i; continue;
            }
            if (rest.empty() && i + 1 < tokens.size() && fieldFromUnit(tokens[i + 1]) != Field::None) {
                set(fieldFromUnit(tokens[i + 1]), number); i += 2; continue;
            }
            if (!rest.empty()) return false;   // "3.1l2": not a number, not a unit
        }
        ++i;
    }

    if (!gotFrequency || !(out.frequencyHz > 0.0)) return false;
    if (!gotQ) out.q = defaultQ(out.type);
    return true;
}

}  // namespace detail

// Parse from an in-memory string, in either format:
//   Peace / Equalizer APO   Filter 1: ON PK Fc 32 Hz Gain 5 dB Q 0.71
//   HonestEQ                band 1: 32 hz, gain 5 db, q 0.71
// "Name:", "HonestEQ version:" and "Date:" lines belong to the app and are
// skipped here, like every other line this reader does not know.
inline std::string parsePeaceProfile(const std::string& text, Profile& out) {
    out.preampDb = 0.0;
    out.bands.clear();

    std::istringstream stream(text);
    std::string line;
    while (std::getline(stream, line)) {
        const std::string t = detail::trim(line);
        if (t.empty() || t[0] == '#') continue;

        std::string key, value;
        if (!detail::splitKeyValue(t, key, value)) continue;

        if (key == "preamp") {
            double v = 0.0;
            std::string rest;
            // "-5.5", "-5.5 dB" or "-5.5dB"; anything else is a typing mistake.
            if (detail::leadingNumber(value, v, rest) && (rest.empty() || rest == "db")) out.preampDb = v;
        } else if (key == "filter" || key == "band") {
            BandSpec b;
            if (detail::parseBandValue(value, b)) out.bands.push_back(b);
        }
        // Anything else (Name:, Channel:, Include:, GraphicEQ:, ...) is ignored.
    }
    return {};
}

inline std::string loadPeaceProfile(const std::string& path, Profile& out) {
    std::ifstream f(path);
    if (!f) return "could not open profile file: " + path;
    std::ostringstream ss;
    ss << f.rdbuf();
    return parsePeaceProfile(ss.str(), out);
}

}  // namespace honesteq
