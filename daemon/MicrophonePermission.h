#ifndef HONESTEQ_MICROPHONE_PERMISSION_H
#define HONESTEQ_MICROPHONE_PERMISSION_H

#include <stdbool.h>

// Called once at startup, before any input unit or watchdog exists.
// Waits for a user decision only if permission has never been determined.
bool honesteq_microphone_authorize(void);

// A read-only check for recovery and permission revocation. Never prompts.
bool honesteq_microphone_authorized(void);

#endif
