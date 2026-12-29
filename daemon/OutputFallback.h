#ifndef HONESTEQ_OUTPUT_FALLBACK_H
#define HONESTEQ_OUTPUT_FALLBACK_H

#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#include <stdint.h>

// Read-only lookup. Never returns a microphone, virtual device, or headphone
// jack, even when the system default is HonestEQ itself.
AudioObjectID honesteq_find_builtin_speakers(void);

// How close a default-output change and a device-list change must be to count
// as one plug/unplug. Raise it if a slow device (Bluetooth) is selected by
// macOS later than this after it appears.
#define HONESTEQ_SYSTEM_SWITCH_WINDOW_NS 3000000000ull

// True when macOS, not the user, changed the default output: the change came
// with a device appearing or disappearing, in either order. A manual pick in
// the Sound menu has no device-list change near it. 0 means "never happened".
bool honesteq_is_system_switch(uint64_t default_change_ns, uint64_t list_change_ns);

#endif
