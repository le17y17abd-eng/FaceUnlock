#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <notify.h>
#import <objc/message.h>

static UIWindow *faceUnlockWindow = nil;
static UIWindow *faceUnlockButtonWindow = nil;

static void LaunchFaceUnlockFromButton(void) {
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    SEL defaultSelector = NSSelectorFromString(@"defaultWorkspace");
    SEL openSelector = NSSelectorFromString(@"openApplicationWithBundleID:");
    if (workspaceClass == Nil || ![workspaceClass respondsToSelector:defaultSelector]) return;
    id (*sendClassMessage)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
    id workspace = sendClassMessage(workspaceClass, defaultSelector);
    if (workspace == nil || ![workspace respondsToSelector:openSelector]) return;
    BOOL (*sendObjectMessage)(id, SEL, id) = (BOOL (*)(id, SEL, id))objc_msgSend;
    sendObjectMessage(workspace, openSelector, @"com.le17y17abd.FaceUnlock");
}

static void ShowFaceUnlockButton(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (faceUnlockButtonWindow == nil) {
            CGRect frame = CGRectMake((UIScreen.mainScreen.bounds.size.width - 156) / 2.0,
                                      UIScreen.mainScreen.bounds.size.height - 112,
                                      156, 48);
            faceUnlockButtonWindow = [[UIWindow alloc] initWithFrame:frame];
            faceUnlockButtonWindow.windowLevel = UIWindowLevelAlert + 2;
            faceUnlockButtonWindow.backgroundColor = UIColor.clearColor;
            UIViewController *controller = [[UIViewController alloc] init];
            controller.view.backgroundColor = UIColor.clearColor;
            faceUnlockButtonWindow.rootViewController = controller;

            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            button.frame = controller.view.bounds;
            button.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            button.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.94];
            button.layer.cornerRadius = 12;
            button.layer.borderWidth = 1;
            button.layer.borderColor = [UIColor colorWithWhite:0.85 alpha:0.8].CGColor;
            [button setTitle:@" FaceUnlock" forState:UIControlStateNormal];
            [button setImage:[UIImage systemImageNamed:@"faceid"] forState:UIControlStateNormal];
            button.tintColor = UIColor.whiteColor;
            [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            faceUnlockButtonHandler = [[FaceUnlockButtonHandler alloc] init];
            [button addTarget:faceUnlockButtonHandler action:@selector(faceUnlockButtonPressed) forControlEvents:UIControlEventTouchUpInside];
            [controller.view addSubview:button];
        }
        faceUnlockButtonWindow.hidden = NO;
    });
}

@interface FaceUnlockButtonHandler : NSObject
- (void)faceUnlockButtonPressed;
@end

@implementation FaceUnlockButtonHandler
- (void)faceUnlockButtonPressed {
    LaunchFaceUnlockFromButton();
}
@end

static FaceUnlockButtonHandler *faceUnlockButtonHandler = nil;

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

        BOOL recognized = [message containsString:@"recognized"];
        UIView *indicator = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 42, 42)];
        indicator.center = CGPointMake(UIScreen.mainScreen.bounds.size.width / 2.0, 48);
        indicator.backgroundColor = recognized
            ? [UIColor colorWithRed:0.08 green:0.55 blue:0.30 alpha:0.96]
            : [UIColor colorWithWhite:0.12 alpha:0.90];
        indicator.layer.cornerRadius = 10;
        indicator.layer.borderWidth = 1.0;
        indicator.layer.borderColor = recognized
            ? [UIColor colorWithRed:0.35 green:0.95 blue:0.58 alpha:1.0].CGColor
            : [UIColor colorWithWhite:0.85 alpha:0.85].CGColor;

        UIImage *faceImage = [UIImage systemImageNamed:@"faceid"];
        UIImageView *faceView = [[UIImageView alloc] initWithImage:faceImage];
        faceView.frame = CGRectMake(10, 10, 22, 22);
        faceView.contentMode = UIViewContentModeScaleAspectFit;
        faceView.tintColor = UIColor.whiteColor;
        [indicator addSubview:faceView];
        [container addSubview:indicator];

        faceUnlockWindow.hidden = NO;
        faceUnlockWindow.alpha = 0;
        [UIView animateWithDuration:0.25 animations:^{
            faceUnlockWindow.alpha = 1;
        }];

        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{
                [UIView animateWithDuration:0.25 animations:^{
                    faceUnlockWindow.alpha = 0;
                } completion:^(BOOL finished) {
                    faceUnlockWindow.hidden = YES;
                }];
            }
        );
    });
}

%hook SBBacklightController

// On iOS 15, source 3 is used for the manual screen wake tested on this device.
- (void)turnOnScreenFullyWithBacklightSource:(long long)source {
    %orig;
    if (source == 3) {
        ShowFaceUnlockBanner(@"Screen wake detected");
        ShowFaceUnlockButton();
    }
}

%end

%ctor {
    int token = 0;
    notify_register_dispatch(
        "com.faceunlock.recognized",
        &token,
        dispatch_get_main_queue(),
        ^(int callbackToken) {
            ShowFaceUnlockBanner(@"Face recognized ✓");
        }
    );

    // Diagnostic indicator confirming that SpringBoard loaded the tweak.
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            ShowFaceUnlockBanner(@"FaceUnlock tweak active");
        }
    );

    %init;
}
