// The daemon applies every band as a peaking filter, whatever type the
// profile file names. Checked by sound, not by reading a field: a +12 dB low
// shelf at 1 kHz would lift a 50 Hz tone by 12 dB; a +12 dB peak at 1 kHz
// leaves 50 Hz almost untouched.
#include "../EqBridge.hpp"
#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

// Level change, in dB, of a sine at `hz` after the profile in `text`.
static double gain_db_at(const std::string& text, double hz) {
    std::string path = std::string(getenv("TMPDIR") ? getenv("TMPDIR") : "/tmp") + "/honesteq_test_profile.txt";
    FILE* f = fopen(path.c_str(), "w");
    assert(f);
    fputs(text.c_str(), f);
    fclose(f);

    const double rate = 48000.0;
    EqBridge* eq = eq_bridge_create(rate);
    assert(eq && eq_bridge_load_profile(eq, path.c_str()) == 0);

    const unsigned frames = 48000;   // 1 s; the last half is steady state
    std::vector<float> buf(frames * 2);
    for (unsigned i = 0; i < frames; ++i) {
        float s = 0.1f * (float)std::sin(2.0 * M_PI * hz * i / rate);
        buf[2 * i] = buf[2 * i + 1] = s;
    }
    // In blocks, as the audio thread does: the bridge refuses a block larger
    // than its scratch buffer.
    for (unsigned done = 0; done < frames; done += 256) {
        eq_bridge_process_interleaved(eq, buf.data() + 2 * done, std::min(256u, frames - done));
    }
    eq_bridge_destroy(eq);

    float peak = 0;
    for (unsigned i = frames / 2; i < frames; ++i) peak = std::fmax(peak, std::fabs(buf[2 * i]));
    return 20.0 * std::log10(peak / 0.1);
}

int main() {
    const std::string shelf = "Preamp: 0 dB\nFilter 1: ON LS Fc 1000 Hz Gain 12 dB Q 0.71\n";
    const std::string peak  = "Preamp: 0 dB\nFilter 1: ON PK Fc 1000 Hz Gain 12 dB Q 0.71\n";

    double shelf_low = gain_db_at(shelf, 50), peak_low = gain_db_at(peak, 50);
    double shelf_mid = gain_db_at(shelf, 1000), peak_mid = gain_db_at(peak, 1000);
    printf("50 Hz: LS file %+.2f dB, PK file %+.2f dB | 1 kHz: LS file %+.2f dB, PK file %+.2f dB\n",
           shelf_low, peak_low, shelf_mid, peak_mid);

    assert(std::fabs(shelf_low - peak_low) < 0.05);   // LS file plays exactly like the PK file
    assert(std::fabs(shelf_mid - peak_mid) < 0.05);
    assert(shelf_low < 1.0);                          // not a shelf: 50 Hz is not lifted
    assert(std::fabs(peak_mid - 12.0) < 0.2);         // the peak itself is there

    // Other types too, and the band count is kept.
    const std::string mixed = "Filter 1: ON HS Fc 1000 Hz Gain 12 dB Q 0.71\nFilter 2: ON LP Fc 5000 Hz\n";
    assert(std::fabs(gain_db_at(mixed, 15000) - gain_db_at(peak, 15000)) < 0.05);
    // The reader inside the daemon takes HonestEQ's short form too: the same
    // band written both ways gives the same sound.
    const std::string native = "preamp: 0 db\nband 1: 1000 hz, gain 12 db, q 0.71\n";
    assert(std::fabs(gain_db_at(native, 1000) - peak_mid) < 0.05);
    assert(std::fabs(gain_db_at(native, 50) - peak_low) < 0.05);
    puts("EQ bridge test passed: every band is applied as a peaking filter, in both file formats.");
    return 0;
}
