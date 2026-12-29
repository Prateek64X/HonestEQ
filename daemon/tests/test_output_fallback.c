#include <CoreAudio/CoreAudio.h>
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    AudioObjectID id;
    UInt32 transport;
    UInt32 terminal;
    bool alive;
    bool output;
} FakeDevice;

static FakeDevice devices[8];
static UInt32 device_count;
static bool fail_size, fail_read, malformed_size;
static AudioObjectID fail_streams_for;

static OSStatus mock_size(AudioObjectID object, const AudioObjectPropertyAddress* address,
                          UInt32 qualifier_size, const void* qualifier, UInt32* size) {
    (void)qualifier_size; (void)qualifier;
    if (fail_size) return kAudioHardwareBadObjectError;
    if (address->mSelector == kAudioHardwarePropertyDevices) {
        assert(object == kAudioObjectSystemObject);
        *size = device_count * sizeof(AudioObjectID) + (malformed_size ? 1 : 0);
        return noErr;
    }
    assert(address->mSelector == kAudioDevicePropertyStreams);
    assert(address->mScope == kAudioDevicePropertyScopeOutput);
    if (object == fail_streams_for) return kAudioHardwareBadObjectError;
    for (UInt32 i = 0; i < device_count; ++i) {
        if (devices[i].id == object) {
            *size = devices[i].output ? sizeof(AudioObjectID) : 0;
            return noErr;
        }
    }
    return kAudioHardwareBadObjectError;
}

static OSStatus mock_data(AudioObjectID object, const AudioObjectPropertyAddress* address,
                          UInt32 qualifier_size, const void* qualifier, UInt32* size, void* data) {
    (void)qualifier_size; (void)qualifier;
    if (fail_read) return kAudioHardwareBadObjectError;
    if (address->mSelector == kAudioHardwarePropertyDevices) {
        assert(*size >= device_count * sizeof(AudioObjectID));
        for (UInt32 i = 0; i < device_count; ++i) ((AudioObjectID*)data)[i] = devices[i].id;
        *size = device_count * sizeof(AudioObjectID);
        return noErr;
    }
    assert(*size == sizeof(UInt32));
    for (UInt32 i = 0; i < device_count; ++i) {
        FakeDevice* d = &devices[i];
        if (object == d->id + 100 && address->mSelector == kAudioStreamPropertyTerminalType) {
            *(UInt32*)data = d->terminal;
            return noErr;
        }
        if (object != d->id) continue;
        switch (address->mSelector) {
            case kAudioDevicePropertyTransportType: *(UInt32*)data = d->transport; return noErr;
            case kAudioDevicePropertyDeviceIsAlive: *(UInt32*)data = d->alive; return noErr;
            case kAudioDevicePropertyStreams: *(UInt32*)data = d->id + 100; return noErr;
            default: assert(false);
        }
    }
    return kAudioHardwareBadObjectError;
}

#define AudioObjectGetPropertyDataSize mock_size
#define AudioObjectGetPropertyData mock_data
#include "../OutputFallback.c"
#undef AudioObjectGetPropertyDataSize
#undef AudioObjectGetPropertyData

int main(void) {
    devices[0] = (FakeDevice){10, kAudioDeviceTransportTypeVirtual, kAudioStreamTerminalTypeSpeaker, true, true};
    devices[1] = (FakeDevice){11, kAudioDeviceTransportTypeBuiltIn, kAudioStreamTerminalTypeMicrophone, true, false};
    devices[2] = (FakeDevice){12, kAudioDeviceTransportTypeBuiltIn, kAudioStreamTerminalTypeHeadphones, true, true};
    devices[3] = (FakeDevice){13, kAudioDeviceTransportTypeUSB, kAudioStreamTerminalTypeSpeaker, true, true};
    devices[4] = (FakeDevice){14, kAudioDeviceTransportTypeBuiltIn, kAudioStreamTerminalTypeSpeaker, true, true};
    device_count = 5;
    assert(honesteq_find_builtin_speakers() == 14);
    devices[4].terminal = OUTPUT_SPEAKER; // Actual MacBook Air hardware representation.
    devices[2].terminal = OUTPUT_HEADPHONES;
    assert(honesteq_find_builtin_speakers() == 14);
    // No names or system-default lookup: a selected virtual output cannot hide speakers.
    devices[4].alive = false;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);
    devices[4].alive = true;
    fail_streams_for = 14;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);
    fail_streams_for = 0;
    fail_read = true;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);
    fail_read = false;
    fail_size = true;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);
    fail_size = false;
    malformed_size = true;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);
    malformed_size = false;
    device_count = 0;
    assert(honesteq_find_builtin_speakers() == kAudioObjectUnknown);

    const uint64_t s1 = 1000000000ull;
    assert(honesteq_is_system_switch(10 * s1, 10 * s1 + 1));   // list then default
    assert(honesteq_is_system_switch(10 * s1 + 1, 10 * s1));   // default then list
    assert(honesteq_is_system_switch(10 * s1, 13 * s1));       // edge of window
    assert(!honesteq_is_system_switch(10 * s1, 13 * s1 + 1));  // manual pick, later
    assert(!honesteq_is_system_switch(20 * s1, 10 * s1));      // manual pick, long after plug
    assert(!honesteq_is_system_switch(0, 10 * s1));            // no default change yet
    assert(!honesteq_is_system_switch(10 * s1, 0));            // no plug/unplug yet
    puts("System-switch tests passed: plug/unplug in either order detected; manual picks and missing events excluded.");
    puts("Speaker fallback tests passed: speakers selected; virtual, mic, jack, USB, offline, missing and failed-query devices excluded.");
    return 0;
}
