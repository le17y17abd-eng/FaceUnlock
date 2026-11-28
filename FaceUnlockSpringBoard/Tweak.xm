#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <notify.h>

static UIWindow *faceUnlockWindow = nil;

// Keep notification tokens alive for SpringBoard lifecycle events.
static int faceUnlockRecognizedToken = 0;
static int screenLitToken = 0;
static int screenBlankedToken = 0;

static void ShowFaceUnlockBanner(NSString *message);

static void FaceUnlockDarwinEvent(
    CFNotificationCenterRef center,
    void *observer,
    CFStringRef name,
    const void *object,
    CFDictionaryRef userInfo
) {
    if (CFStringCompare(name, CFSTR("com.apple.springboard.hasLitScreen"), 0) == kCFCompareEqualTo) {
        ShowFaceUnlockBanner(@"Screen wake detected");
    }
}

static void ShowFaceUnlockBanner(NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (faceUnlockWindow == nil) {
            faceUnlockWindow = [[UIWindow alloc]
                initWithFrame:[UIScreen mainScreen].bounds];
            faceUnlockWindow.windowLevel = UIWindowLevelAlert + 1;
            faceUnlockWindow.backgroundColor = UIColor.clearColor;
            faceUnlockWindow.userInteractionEnabled = NO;

            UIViewController *controller = [[UIViewController alloc] init];
            controller.view.backgroundColor = UIColor.clearColor;
            faceUnlockWindow.rootViewController = controller;
        }

        UIView *container = faceUnlockWindow.rootViewController.view;
        [container.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

        UILabel *label = [[UILabel alloc] init];
        label.text = message;
        label.textColor = UIColor.whiteColor;
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
        label.backgroundColor = [UIColor colorWithRed:0.05 green:0.35 blue:0.22 alpha:0.95];
        label.layer.cornerRadius = 18;
        label.clipsToBounds = YES;
        label.frame = CGRectMake(25, 85, UIScreen.mainScreen.bounds.size.width - 50, 55);

        [container addSubview:label];
        faceUnlockWindow.hidden = NO;
        faceUnlockWindow.alpha = 0;

        [UIView animateWithDuration:0.3 animations:^{
            faceUnlockWindow.alpha = 1;
        }];

        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{
                [UIView animateWithDuration:0.3 animations:^{
                    faceUnlockWindow.alpha = 0;
                } completion:^(BOOL finished) {
                    faceUnlockWindow.hidden = YES;
                }];
            }
        );
    });
}


%ctor {
    // Listen for the libnotify signal posted by the FaceUnlock app.
    notify_register_dispatch(
        "com.faceunlock.recognized",
        &faceUnlockRecognizedToken,
        dispatch_get_main_queue(),
        ^(int callbackToken) {
            ShowFaceUnlockBanner(@"Face recognized ✓");
        }
    );

    // Diagnostic only: observe SpringBoard screen wake/blank events.
    // This does not start the camera or bypass the iOS lock screen.
    notify_register_dispatch(
        "com.apple.springboard.hasLitScreen",
        &screenLitToken,
        dispatch_get_main_queue(),
        ^(int callbackToken) {
            ShowFaceUnlockBanner(@"Screen wake detected");
        }
    );

    notify_register_dispatch(
        "com.apple.springboard.hasBlankedScreen",
        &screenBlankedToken,
        dispatch_get_main_queue(),
        ^(int callbackToken) {
            // Screen-off event observed; no UI is shown while blanked.
        }
    );

    // Also observe SpringBoard's Darwin screen-state notifications.
    // This is a diagnostic only; it does not access the camera.
    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        FaceUnlockDarwinEvent,
        CFSTR("com.apple.springboard.hasLitScreen"),
        NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately
    );

    // Diagnostic: confirms that SpringBoard loaded this tweak.
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            ShowFaceUnlockBanner(@"FaceUnlock tweak active");
        }
    );
}
