#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <notify.h>

static UIWindow *faceUnlockWindow = nil;

// Keep notification tokens alive for SpringBoard lifecycle events.
static void ShowFaceUnlockBanner(NSString *message);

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


%hook SBBacklightController

// On iOS 15, source 3 corresponds to a manual power-button wake.
- (void)turnOnScreenFullyWithBacklightSource:(long long)source {
    %orig;
    if (source == 3) {
        ShowFaceUnlockBanner(@"Screen wake detected");
    }
}

%end

%ctor {
    // Listen for the libnotify signal posted by the FaceUnlock app.
    int token = 0;
    notify_register_dispatch(
        "com.faceunlock.recognized",
        &token,
        dispatch_get_main_queue(),
        ^(int callbackToken) {
            ShowFaceUnlockBanner(@"Face recognized ✓");
        }
    );

    // Diagnostic: confirms that SpringBoard loaded this tweak.
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            ShowFaceUnlockBanner(@"FaceUnlock tweak active");
        }
    );

    // Install Logos hooks into SpringBoard.
    %init;
}
