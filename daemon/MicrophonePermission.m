#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdio.h>
#include "MicrophonePermission.h"

// Only one startup request may be outstanding, even if a future caller
// invokes onboarding concurrently. Never request again in this process.
static pthread_mutex_t permission_mutex = PTHREAD_MUTEX_INITIALIZER;
static bool permission_requested = false;

bool honesteq_microphone_authorized(void) {
    @autoreleasepool {
        return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]
            == AVAuthorizationStatusAuthorized;
    }
}

bool honesteq_microphone_authorize(void) {
    pthread_mutex_lock(&permission_mutex);
    @autoreleasepool {
        AVAuthorizationStatus status =
            [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        if (status == AVAuthorizationStatusNotDetermined && !permission_requested) {
            permission_requested = true;
            fprintf(stderr, "[permission] Waiting for microphone consent for HonestEQ Audio (pid=%d).\n",
                    (int)[NSProcessInfo processInfo].processIdentifier);
            dispatch_semaphore_t decision = dispatch_semaphore_create(0);
            [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
                                    completionHandler:^(BOOL granted) {
                fprintf(stderr, "[permission] User decision: %s.\n", granted ? "allowed" : "denied");
                dispatch_semaphore_signal(decision);
            }];
            // The AVFoundation completion runs off the main queue. No audio
            // or watchdog runs while the user considers the system dialog.
            dispatch_semaphore_wait(decision, DISPATCH_TIME_FOREVER);
            status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        }
        bool allowed = status == AVAuthorizationStatusAuthorized;
        fprintf(stderr, "[permission] Microphone state=%ld (%s).\n", (long)status,
                allowed ? "authorized" : "audio will remain stopped");
        if (!allowed) {
            fprintf(stderr, "[permission] Enable HonestEQ Audio in System Settings > Privacy & Security > Microphone, then restart its LaunchAgent.\n");
        }
        pthread_mutex_unlock(&permission_mutex);
        return allowed;
    }
}
