//
//  RDDockController.m
//  RoundyDock
//
//  iOS 6 port of LegacyUI's dock implementation (Dock/CUIDockController.m).
//
//  The dock container itself is never replaced. We swizzle its getter and the
//  icon list's -layoutSubviews, insert one glass capsule below the icons, and
//  hide the native bar, reflections and label views. Disabling the tweak puts
//  every one of those back.
//

#import "RDDockController.h"
#import "RDDockView.h"
#import "RDSettings.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

static char kRDGlassAssociationKey;
static char kRDStateAssociationKey;

static IMP g_origDockContainerView = NULL;
static IMP g_origListLayout = NULL;
static dispatch_once_t g_hooksOnce;
static BOOL g_hooksInstalled = NO;
static __weak UIView *g_knownContainer = nil;
static BOOL g_applying = NO;

#pragma mark - Settings

static BOOL RDReadEnabled(void)
{
    NSDictionary *file = [NSDictionary dictionaryWithContentsOfFile:RDSettingsPath];
    id value = [file objectForKey:@"enabled"];
    if ([value isKindOfClass:[NSNumber class]])
        return [value boolValue];

    CFPropertyListRef raw = CFPreferencesCopyAppValue(
        CFSTR("enabled"), (CFStringRef)RDSettingsDomain);
    if (raw != NULL) {
        BOOL result = YES;
        if (CFGetTypeID(raw) == CFBooleanGetTypeID()) {
            result = CFBooleanGetValue((CFBooleanRef)raw);
        } else {
            id object = (__bridge id)raw;
            if ([object isKindOfClass:[NSNumber class]])
                result = [object boolValue];
        }
        CFRelease(raw);
        return result;
    }

    return YES;
}

#pragma mark - Original layer state

@interface RDHiddenView : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic, assign) BOOL wasHidden;
@end

@implementation RDHiddenView
@end

@interface RDDockState : NSObject {
    void *_containerContents;
    BOOL _containerHadContents;
    void *_iconListContents;
    BOOL _iconListHadContents;
}

@property (nonatomic, assign) BOOL capturedContainer;
@property (nonatomic, assign) BOOL capturedIconList;
@property (nonatomic, strong) UIView *iconList;
@property (nonatomic, strong) UIColor *containerBackgroundColor;
@property (nonatomic, strong) UIColor *iconListBackgroundColor;
@property (nonatomic, strong) NSMutableArray *hiddenViews;

- (void)captureContainer:(UIView *)container;
- (void)captureIconList:(UIView *)iconList;
- (void)hideView:(UIView *)view;
- (void)restoreForContainer:(UIView *)container;

@end

static void *RDRetainLayerContents(CALayer *layer, BOOL *hadContents)
{
    id contents = layer.contents;
    *hadContents = (contents != nil);
    if (contents == nil)
        return NULL;
    return (void *)CFRetain((__bridge CFTypeRef)contents);
}

static void RDRestoreLayerContents(CALayer *layer, void **stored, BOOL hadContents)
{
    if (stored != NULL && *stored != NULL && hadContents)
        layer.contents = (__bridge id)*stored;
    else
        layer.contents = nil;

    if (stored != NULL && *stored != NULL) {
        CFRelease(*stored);
        *stored = NULL;
    }
}

@implementation RDDockState

- (id)init
{
    self = [super init];
    if (self)
        _hiddenViews = [[NSMutableArray alloc] init];
    return self;
}

- (void)dealloc
{
    if (_containerContents != NULL)
        CFRelease(_containerContents);
    if (_iconListContents != NULL)
        CFRelease(_iconListContents);
}

- (void)captureContainer:(UIView *)container
{
    if (_capturedContainer || container == nil)
        return;
    _capturedContainer = YES;
    _containerContents = RDRetainLayerContents(container.layer, &_containerHadContents);
    _containerBackgroundColor = container.backgroundColor;
}

- (void)captureIconList:(UIView *)iconList
{
    if (_capturedIconList || iconList == nil)
        return;
    _capturedIconList = YES;
    self.iconList = iconList;
    _iconListContents = RDRetainLayerContents(iconList.layer, &_iconListHadContents);
    _iconListBackgroundColor = iconList.backgroundColor;
}

- (void)hideView:(UIView *)view
{
    if (view == nil)
        return;

    for (RDHiddenView *entry in _hiddenViews) {
        if (entry.view == view) {
            view.hidden = YES;
            return;
        }
    }

    RDHiddenView *entry = [[RDHiddenView alloc] init];
    entry.view = view;
    entry.wasHidden = view.hidden;
    [_hiddenViews addObject:entry];
    view.hidden = YES;
}

- (void)restoreForContainer:(UIView *)container
{
    if (_capturedContainer && container != nil) {
        RDRestoreLayerContents(container.layer, &_containerContents, _containerHadContents);
        container.backgroundColor = _containerBackgroundColor;
    }

    if (_capturedIconList && _iconList != nil) {
        RDRestoreLayerContents(_iconList.layer, &_iconListContents, _iconListHadContents);
        _iconList.backgroundColor = _iconListBackgroundColor;
    }

    for (RDHiddenView *entry in _hiddenViews)
        entry.view.hidden = entry.wasHidden;
    [_hiddenViews removeAllObjects];
}

@end

#pragma mark - View helpers

static UIView *RDFindIconList(UIView *hostView)
{
    for (UIView *sub in hostView.subviews) {
        if ([NSStringFromClass([sub class]) rangeOfString:@"IconList"].location != NSNotFound)
            return sub;
    }
    return nil;
}

static CGRect RDIconUnionFrame(UIView *iconList)
{
    CGRect unionRect = CGRectNull;
    for (UIView *sub in iconList.subviews) {
        if ([NSStringFromClass([sub class]) rangeOfString:@"IconView"].location == NSNotFound)
            continue;

        if (CGRectIsNull(unionRect))
            unionRect = sub.frame;
        else
            unionRect = CGRectUnion(unionRect, sub.frame);
    }

    if (CGRectIsNull(unionRect) || CGRectIsEmpty(unionRect))
        return CGRectNull;

    return CGRectOffset(unionRect, iconList.frame.origin.x, iconList.frame.origin.y);
}

static void RDHideLabels(UIView *view, UIView *glass, RDDockState *state)
{
    for (UIView *sub in view.subviews) {
        if (sub == glass)
            continue;
        if ([NSStringFromClass([sub class]) rangeOfString:@"IconLabel"].location != NSNotFound)
            [state hideView:sub];
        RDHideLabels(sub, glass, state);
    }
}

static void RDHideReflections(UIView *view, RDDockState *state)
{
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UIImageView class]] &&
            ![NSStringFromClass([sub class]) hasPrefix:@"SBIcon"]) {
            CGFloat overflow = sub.frame.origin.y + sub.frame.size.height
                               - view.bounds.size.height;
            if (overflow > 10.0)
                [state hideView:sub];
        }
        RDHideReflections(sub, state);
    }
}

static void RDHideNativeDockBar(UIView *container, RDDockState *state)
{
    Class controllerClass = NSClassFromString(@"SBIconController");
    if (controllerClass == nil ||
        !class_getClassMethod(controllerClass, @selector(sharedInstance)))
        return;

    id shared = ((id (*)(id, SEL))objc_msgSend)((id)controllerClass,
                                               @selector(sharedInstance));
    if (shared == nil || ![shared respondsToSelector:@selector(contentView)])
        return;

    UIView *contentView = ((id (*)(id, SEL))objc_msgSend)(shared,
                                                         @selector(contentView));
    if (![contentView isKindOfClass:[UIView class]])
        return;

    for (UIView *sub in contentView.subviews) {
        if (container != nil && [container isDescendantOfView:sub])
            continue;
        if ([NSStringFromClass([sub class]) rangeOfString:@"ScrollView"].location != NSNotFound)
            continue;

        BOOL bottomAnchored = sub.frame.origin.y + sub.frame.size.height
                              >= contentView.bounds.size.height - 4.0;
        BOOL wide = sub.frame.size.width >= contentView.bounds.size.width * 0.6;
        if (bottomAnchored && wide)
            [state hideView:sub];
    }
}

static CGRect RDFrameForDock(UIView *container, UIView *iconList)
{
    CGRect glassFrame;

    if (iconList != nil) {
        CGRect unionRect = RDIconUnionFrame(iconList);
        if (!CGRectIsNull(unionRect)) {
            CGFloat labelTrim = MIN(16.0, unionRect.size.height * 0.25);
            unionRect.size.height -= labelTrim;

            CGFloat padX = 8.0;
            CGFloat padY = 6.0;
            glassFrame = CGRectMake(unionRect.origin.x - padX,
                                    unionRect.origin.y - padY,
                                    unionRect.size.width + padX * 2.0,
                                    unionRect.size.height + padY * 2.0);

            CGRect dockBounds = CGRectInset(container.bounds, 2.0, 0.0);
            CGRect clamped = CGRectIntersection(glassFrame, dockBounds);
            if (!CGRectIsEmpty(clamped))
                glassFrame = clamped;
        } else {
            glassFrame = CGRectInset(iconList.frame, -6, -6);
        }
    } else {
        glassFrame = CGRectInset(container.bounds, 5, 3);
    }

    return glassFrame;
}

#pragma mark - Apply / restore

static void RDApply(UIView *container)
{
    if (container == nil || ![container isKindOfClass:[UIView class]])
        return;

    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            RDApply(container);
        });
        return;
    }

    if (g_applying)
        return;
    g_applying = YES;

    @autoreleasepool {
        BOOL enabled = RDReadEnabled();

        RDDockView *glass = objc_getAssociatedObject(container,
                                                     &kRDGlassAssociationKey);
        RDDockState *state = objc_getAssociatedObject(container,
                                                      &kRDStateAssociationKey);

        if (!enabled) {
            if (glass != nil) {
                [glass removeFromSuperview];
                objc_setAssociatedObject(container, &kRDGlassAssociationKey,
                                         nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (state != nil) {
                [state restoreForContainer:container];
                objc_setAssociatedObject(container, &kRDStateAssociationKey,
                                         nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            g_applying = NO;
            return;
        }

        UIView *iconList = RDFindIconList(container);

        if (state == nil) {
            state = [[RDDockState alloc] init];
            objc_setAssociatedObject(container, &kRDStateAssociationKey,
                                     state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [state captureContainer:container];
        }
        if (!state.capturedIconList && iconList != nil)
            [state captureIconList:iconList];

        // Everything in the dock container except the icons and our glass is
        // the native background / separator chrome.
        for (UIView *sub in container.subviews) {
            if (sub == glass || sub == iconList)
                continue;
            if ([NSStringFromClass([sub class]) rangeOfString:@"IconList"].location != NSNotFound)
                continue;
            [state hideView:sub];
        }

        if (glass == nil) {
            glass = [[RDDockView alloc] initWithFrame:CGRectZero];
            objc_setAssociatedObject(container, &kRDGlassAssociationKey,
                                     glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            if (iconList != nil)
                [container insertSubview:glass belowSubview:iconList];
            else if (container.subviews.count > 1)
                [container insertSubview:glass atIndex:1];
            else
                [container insertSubview:glass atIndex:0];
        }

        // The iOS 6 dock background is layer contents, not a UIView.
        container.layer.contents = nil;
        container.backgroundColor = [UIColor clearColor];

        if (iconList != nil) {
            iconList.layer.contents = nil;
            iconList.backgroundColor = [UIColor clearColor];
            for (UIView *sub in iconList.subviews) {
                if ([sub isKindOfClass:[UIImageView class]])
                    [state hideView:sub];
            }
            RDHideReflections(iconList, state);
        }

        RDHideNativeDockBar(container, state);
        RDHideLabels(container, glass, state);

        glass.frame = RDFrameForDock(container, iconList);
    }

    g_applying = NO;
}

#pragma mark - Swizzles

static id RDDockContainerSwizzled(id self, SEL _cmd)
{
    id container = nil;
    if (g_origDockContainerView != NULL)
        container = ((id (*)(id, SEL))g_origDockContainerView)(self, _cmd);

    g_knownContainer = (UIView *)container;
    RDApply((UIView *)container);
    return container;
}

static void RDListLayoutSwizzled(id self, SEL _cmd)
{
    if (g_origListLayout != NULL)
        ((void (*)(id, SEL))g_origListLayout)(self, _cmd);

    UIView *container = g_knownContainer;
    if (container != nil && ((UIView *)self).superview == container)
        RDApply(container);
}

static void RDInstallHooks(void)
{
    dispatch_once(&g_hooksOnce, ^{
        Class iconControllerClass = NSClassFromString(@"SBIconController");
        Class listClass = NSClassFromString(@"SBDockIconListView");
        if (iconControllerClass != Nil) {
            Method containerMethod = class_getInstanceMethod(iconControllerClass,
                                                             @selector(dockContainerView));
            if (containerMethod != NULL) {
                if (class_addMethod(iconControllerClass,
                                    @selector(dockContainerView),
                                    (IMP)RDDockContainerSwizzled,
                                    method_getTypeEncoding(containerMethod))) {
                    g_origDockContainerView = method_getImplementation(containerMethod);
                } else {
                    g_origDockContainerView = method_setImplementation(containerMethod,
                                                                       (IMP)RDDockContainerSwizzled);
                }
            }
        }

        if (listClass != Nil) {
            Method listMethod = class_getInstanceMethod(listClass,
                                                        @selector(layoutSubviews));
            if (listMethod != NULL) {
                if (class_addMethod(listClass,
                                    @selector(layoutSubviews),
                                    (IMP)RDListLayoutSwizzled,
                                    method_getTypeEncoding(listMethod))) {
                    g_origListLayout = method_getImplementation(listMethod);
                } else {
                    g_origListLayout = method_setImplementation(listMethod,
                                                                (IMP)RDListLayoutSwizzled);
                }
            }
        }

        g_hooksInstalled = (g_origDockContainerView != NULL);
    });
}

static void RDRelayout(void)
{
    if (!g_hooksInstalled)
        return;

    Class controllerClass = NSClassFromString(@"SBIconController");
    if (controllerClass == Nil ||
        !class_getClassMethod(controllerClass, @selector(sharedInstance)))
        return;

    id shared = ((id (*)(id, SEL))objc_msgSend)((id)controllerClass,
                                               @selector(sharedInstance));
    if (shared != nil && [shared respondsToSelector:@selector(dockContainerView)])
        ((id (*)(id, SEL))objc_msgSend)(shared, @selector(dockContainerView));
}

#pragma mark - Controller

@implementation RDDockController

+ (instancetype)sharedInstance
{
    static RDDockController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[RDDockController alloc] init];
    });
    return instance;
}

- (void)activate
{
    RDInstallHooks();
    RDRelayout();
}

- (void)reload
{
    RDRelayout();
}

@end