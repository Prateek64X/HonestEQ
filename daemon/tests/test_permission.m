#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#include <assert.h>

static AVAuthorizationStatus mock_status;
static AVAuthorizationStatus mock_decision_status;
static BOOL mock_granted;
static int mock_requests;

@interface TestCaptureDevice : NSObject
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(AVMediaType)type;
+ (void)requestAccessForMediaType:(AVMediaType)type completionHandler:(void (^)(BOOL))handler;
@end

@implementation TestCaptureDevice
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(AVMediaType)type {
    assert([type isEqualToString:AVMediaTypeAudio]);
    return mock_status;
}
+ (void)requestAccessForMediaType:(AVMediaType)type completionHandler:(void (^)(BOOL))handler {
    assert([type isEqualToString:AVMediaTypeAudio]);
    mock_requests++;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        mock_status = mock_decision_status;
        handler(mock_granted);
    });
}
@end

// Exercise the production gate without calling TCC or opening audio.
#define AVCaptureDevice TestCaptureDevice
#include "../MicrophonePermission.m"
#undef AVCaptureDevice

static void reset(AVAuthorizationStatus status) {
    mock_status = status;
    mock_requests = 0;
    permission_requested = false;
}

int main(void) {
    @autoreleasepool {
        reset(AVAuthorizationStatusAuthorized);
        assert(honesteq_microphone_authorize());
        assert(honesteq_microphone_authorize());
        assert(mock_requests == 0);

        reset(AVAuthorizationStatusDenied);
        assert(!honesteq_microphone_authorize());
        assert(!honesteq_microphone_authorized());
        assert(mock_requests == 0);

        reset(AVAuthorizationStatusRestricted);
        assert(!honesteq_microphone_authorize());
        assert(mock_requests == 0);

        reset(AVAuthorizationStatusNotDetermined);
        mock_decision_status = AVAuthorizationStatusAuthorized;
        mock_granted = YES;
        assert(!honesteq_microphone_authorized());
        assert(mock_requests == 0); // A recovery check must never prompt.
        assert(honesteq_microphone_authorize());
        assert(honesteq_microphone_authorize());
        assert(mock_requests == 1);

        mock_status = AVAuthorizationStatusDenied; // Revoked after a successful grant.
        assert(!honesteq_microphone_authorized());
        assert(!honesteq_microphone_authorize());
        assert(mock_requests == 1);

        reset(AVAuthorizationStatusNotDetermined);
        mock_decision_status = AVAuthorizationStatusAuthorized;
        dispatch_apply(16, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^(size_t index) {
            (void)index;
            assert(honesteq_microphone_authorize());
        });
        assert(mock_requests == 1); // Concurrent callers share the first decision.

        reset(AVAuthorizationStatusNotDetermined);
        mock_decision_status = AVAuthorizationStatusDenied;
        mock_granted = NO;
        assert(!honesteq_microphone_authorize());
        assert(!honesteq_microphone_authorize());
        assert(mock_requests == 1);

        reset(AVAuthorizationStatusNotDetermined);
        mock_decision_status = AVAuthorizationStatusNotDetermined;
        mock_granted = YES;
        assert(!honesteq_microphone_authorize()); // A callback alone is not proof of a saved grant.
        assert(!honesteq_microphone_authorize());
        assert(mock_requests == 1);

        puts("Permission tests passed: existing consent, denial, restriction, grant, revocation, concurrent callers, and failed persistence.");
    }
    return 0;
}
