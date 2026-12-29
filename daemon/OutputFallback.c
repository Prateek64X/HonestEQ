#include "OutputFallback.h"
#include <IOKit/audio/IOAudioTypes.h>
#include <stdbool.h>
#include <stdlib.h>

static AudioObjectID* read_object_list(AudioObjectID object,
                                      AudioObjectPropertySelector selector,
                                      AudioObjectPropertyScope scope,
                                      UInt32* count) {
    *count = 0;
    AudioObjectPropertyAddress address = {
        selector, scope, kAudioObjectPropertyElementMain,
    };
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &address, 0, NULL, &size) != noErr ||
        size == 0 || size % sizeof(AudioObjectID) != 0) return NULL;
    UInt32 capacity = size;
    AudioObjectID* objects = malloc(capacity);
    if (!objects) return NULL;
    if (AudioObjectGetPropertyData(object, &address, 0, NULL, &size, objects) != noErr ||
        size > capacity || size % sizeof(AudioObjectID) != 0) {
        free(objects);
        return NULL;
    }
    *count = size / sizeof(AudioObjectID);
    return objects;
}

static bool read_uint32(AudioObjectID object, AudioObjectPropertySelector selector,
                        UInt32* value) {
    AudioObjectPropertyAddress address = {
        selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain,
    };
    UInt32 size = sizeof(*value);
    return AudioObjectGetPropertyData(object, &address, 0, NULL, &size, value) == noErr
        && size == sizeof(*value);
}

AudioObjectID honesteq_find_builtin_speakers(void) {
    UInt32 count = 0;
    AudioObjectID* devices = read_object_list(kAudioObjectSystemObject,
        kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, &count);
    AudioObjectID result = kAudioObjectUnknown;
    for (UInt32 i = 0; i < count && result == kAudioObjectUnknown; ++i) {
        UInt32 transport = 0, alive = 0;
        if (!read_uint32(devices[i], kAudioDevicePropertyTransportType, &transport) ||
            transport != kAudioDeviceTransportTypeBuiltIn ||
            !read_uint32(devices[i], kAudioDevicePropertyDeviceIsAlive, &alive) || !alive)
            continue;

        UInt32 stream_count = 0;
        AudioObjectID* streams = read_object_list(devices[i], kAudioDevicePropertyStreams,
            kAudioDevicePropertyScopeOutput, &stream_count);
        for (UInt32 j = 0; j < stream_count; ++j) {
            UInt32 terminal = 0;
            if (read_uint32(streams[j], kAudioStreamPropertyTerminalType, &terminal) &&
                // Built-in Apple devices can report the older IOKit terminal
                // code (0x0301), rather than Core Audio's four-character code.
                (terminal == kAudioStreamTerminalTypeSpeaker || terminal == OUTPUT_SPEAKER)) {
                result = devices[i];
                break;
            }
        }
        free(streams);
    }
    free(devices);
    return result;
}

bool honesteq_is_system_switch(uint64_t default_change_ns, uint64_t list_change_ns) {
    if (default_change_ns == 0 || list_change_ns == 0) return false;
    uint64_t gap = default_change_ns > list_change_ns
        ? default_change_ns - list_change_ns
        : list_change_ns - default_change_ns;
    return gap <= HONESTEQ_SYSTEM_SWITCH_WINDOW_NS;
}
