#ifndef HONESTEQ_OUTPUT_FALLBACK_H
#define HONESTEQ_OUTPUT_FALLBACK_H

#include <CoreAudio/CoreAudio.h>

// Read-only lookup. Never returns a microphone, virtual device, or headphone
// jack, even when the system default is HonestEQ itself.
AudioObjectID honesteq_find_builtin_speakers(void);

#endif
