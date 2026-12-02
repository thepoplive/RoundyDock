//
//  Tweak.m
//  RoundyDock
//
//  Entry point. The dock itself is built at runtime in RDDockController; this
//  file only starts it after SpringBoard is ready and listens for the settings
//  toggle.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "RDDockController.h"
#import "RDSettings.h"

static void RDConfigChanged(CFNotificationCenterRef center,
                            void *observer,
                            CFStringRef name,
                            const void *object,
                            CFDictionaryRef userInfo)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [[RDDockController sharedInstance] reload];
    });
}

__attribute__((constructor))
static void RDInitialize(void)
{
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        RDConfigChanged,
                                        CFSTR(RDSettingsNotification),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        NSLog(@"[RoundyDock] loaded");
    }

    // SBIconController and the dock container are not ready at constructor
    // time. LegacyUI waits one second before touching them; the same delay is
    // used here. The dock getter swizzle catches every later layout as well.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[RDDockController sharedInstance] activate];
    });
}