// DKCompatGlass.xm — iOS 18–25 fallback for DYKiller's top and bottom liquid-glass controls.
// Deliberately hooks only the two Douyin containers; it does not swizzle UIView globally.
#import "DKCompatGlassView.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKAdjustRange.h"
#import <objc/runtime.h>

static char kDKCompatTopCenterKey;
static char kDKCompatTopLeftKey;
static char kDKCompatTopRightKey;
static char kDKCompatBottomKey;
static char kDKCompatPlusKey;
static __weak UIView *gDKCompatBottomBar;

static id DKCompatObject(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try { return [object valueForKey:key]; }
    @catch (__unused NSException *e) { return nil; }
}

static UIView *DKCompatValue(UIView *view, NSString *key) {
    id value = DKCompatObject(view, key);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static void DKCompatUpdateGeometry(DKCompatGlassView *glass, CGRect frame, CGFloat radius) {
    if (!glass) return;
    BOOL hasExistingGeometry = glass.superview && glass.window && !CGRectIsEmpty(glass.frame);
    BOOL changed = !CGRectEqualToRect(glass.frame, frame) ||
                   fabs(glass.layer.cornerRadius - radius) > 0.25;
    if (!changed) return;

    if (!hasExistingGeometry) {
        glass.frame = frame;
        glass.layer.cornerRadius = radius;
        return;
    }

    // Animate only real geometry changes. Repeated layout passes with identical
    // values are ignored, avoiding a stream of redundant animations while scrolling.
    [UIView animateWithDuration:0.22
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState |
                                UIViewAnimationOptionAllowUserInteraction |
                                UIViewAnimationOptionCurveEaseInOut
                     animations:^{
        glass.frame = frame;
        glass.layer.cornerRadius = radius;
    } completion:nil];
}

static DKCompatGlassView *DKCompatGlass(UIView *host, const void *key, CGRect frame, CGFloat radius, BOOL clear) {
    if (!host || CGRectIsEmpty(frame)) return nil;
    DKCompatGlassView *glass = objc_getAssociatedObject(host, key);
    if (!glass) {
        glass = [[DKCompatGlassView alloc] initWithClear:clear];
        objc_setAssociatedObject(host, key, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host insertSubview:glass atIndex:0];
    }
    glass.clear = clear;
    DKCompatUpdateGeometry(glass, frame, radius);
    glass.layer.masksToBounds = YES;
    return glass;
}

static CGRect DKCompatFrameInContainer(UIView *view, UIView *container) {
    if (!view || !container || view.window != container.window) return CGRectZero;
    return [view convertRect:view.bounds toView:container];
}

static void DKCompatApplyTopBar(UIView *container) {
    if (@available(iOS 26.0, *)) return;
    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:DKKeyTopBarGlass];
    if (!enabled) {
        for (NSValue *keyValue in @[ [NSValue valueWithPointer:&kDKCompatTopCenterKey],
                                     [NSValue valueWithPointer:&kDKCompatTopLeftKey],
                                     [NSValue valueWithPointer:&kDKCompatTopRightKey] ]) {
            const void *key = [keyValue pointerValue];
            DKCompatGlassView *glass = objc_getAssociatedObject(container, key);
            [glass removeFromSuperview];
            objc_setAssociatedObject(container, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    UIView *control = DKCompatValue(container, @"segmentControlView");
    UIView *scroll = DKCompatValue(control, @"multiTabSegmentedControlScollWrapperView");
    UIView *left = DKCompatValue(container, @"leftContentView");
    UIView *right = DKCompatValue(container, @"discoverEntranceContentView");
    BOOL clear = [[NSUserDefaults standardUserDefaults] boolForKey:DKKeyTopBarGlassClear];
    CGFloat scale = MAX(0.55, MIN(1.35, DKAdjustValue(DKKeyTopBarGlassHeight) / 100.0));
    CGFloat diameter = 36.0 * scale;
    if (scroll && control) {
        CGRect strip = DKCompatFrameInContainer(scroll, container);
        CGFloat h = MIN(diameter, MAX(24.0, CGRectGetHeight(strip)));
        CGRect frame = CGRectMake(CGRectGetMinX(strip) - 5.0, CGRectGetMidY(strip) - h / 2.0,
                                  CGRectGetWidth(strip) + 10.0, h);
        CGFloat length = MAX(0.70, MIN(1.35, DKAdjustValue(DKKeyTopBarGlassLength) / 100.0));
        frame.size.width *= length;
        frame.origin.x = CGRectGetMidX(strip) - frame.size.width / 2.0;
        DKCompatGlass(container, &kDKCompatTopCenterKey, frame, h / 2.0, clear);
    }
    if (left) {
        CGRect f = DKCompatFrameInContainer(left, container);
        CGFloat d = MIN(diameter, MIN(CGRectGetWidth(f), CGRectGetHeight(f)));
        DKCompatGlass(container, &kDKCompatTopLeftKey,
                      CGRectMake(CGRectGetMidX(f)-d/2, CGRectGetMidY(f)-d/2, d, d), d/2, clear);
    }
    if (right) {
        CGRect f = DKCompatFrameInContainer(right, container);
        CGFloat d = MIN(diameter, MIN(CGRectGetWidth(f), CGRectGetHeight(f)));
        DKCompatGlass(container, &kDKCompatTopRightKey,
                      CGRectMake(CGRectGetMidX(f)-d/2, CGRectGetMidY(f)-d/2, d, d), d/2, clear);
    }
}

static void DKCompatApplyBottomBar(UIView *bar) {
    if (@available(iOS 26.0, *)) return;
    gDKCompatBottomBar = bar;
    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:DKKeyGlassTabBar];
    DKCompatGlassView *glass = objc_getAssociatedObject(bar, &kDKCompatBottomKey);
    DKCompatGlassView *plusGlass = objc_getAssociatedObject(bar, &kDKCompatPlusKey);
    if (!enabled) {
        [glass removeFromSuperview];
        [plusGlass removeFromSuperview];
        objc_setAssociatedObject(bar, &kDKCompatBottomKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kDKCompatPlusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CGRect bounds = bar.bounds;
    if (CGRectIsEmpty(bounds)) return;
    CGFloat hScale = MAX(0.65, MIN(1.25, DKAdjustValue(DKKeyGlassTabBarCapsuleHeight) / 100.0));
    CGFloat h = MIN(54.0 * hScale, MAX(30.0, CGRectGetHeight(bounds) - 8.0));
    CGFloat widthScale = MAX(0.70, MIN(1.0, DKAdjustValue(DKKeyGlassTabBarCapsuleLength) / 100.0));
    CGFloat w = MAX(160.0, (CGRectGetWidth(bounds) - 32.0) * widthScale);
    CGRect frame = CGRectMake(CGRectGetMidX(bounds) - w/2.0,
                              CGRectGetMaxY(bounds) - h - 7.0, w, h);
    if (!glass) {
        glass = [[DKCompatGlassView alloc] initWithClear:[[NSUserDefaults standardUserDefaults] boolForKey:DKKeyGlassTabBarClear]];
        objc_setAssociatedObject(bar, &kDKCompatBottomKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // Insert above native background/blur views, but below tab buttons and labels.
        NSUInteger index = 0;
        for (NSUInteger i = 0; i < bar.subviews.count; i++) {
            UIView *candidate = bar.subviews[i];
            NSString *name = NSStringFromClass(candidate.class);
            if ([name containsString:@"Background"] || [name containsString:@"Blur"] ||
                [name containsString:@"Backdrop"] || [name containsString:@"SkinContainer"]) index = i + 1;
        }
        [bar insertSubview:glass atIndex:MIN(index, bar.subviews.count)];
    }
    BOOL clear = [[NSUserDefaults standardUserDefaults] boolForKey:DKKeyGlassTabBarClear];
    glass.clear = clear;
    DKCompatUpdateGeometry(glass, frame, h / 2.0);
    glass.layer.masksToBounds = YES;

    // The center publish button gets its own independently adjustable glass disc.
    NSArray *buttons = DKCompatObject(bar, @"tabBarButtons");
    UIView *publishButton = nil;
    for (id candidate in buttons) {
        id type = DKCompatObject(candidate, @"type");
        if ([type respondsToSelector:@selector(longLongValue)]
            && [type longLongValue] == 2 && [candidate isKindOfClass:UIView.class]) {
            publishButton = candidate;
            break;
        }
    }
    if (publishButton) {
        if (!plusGlass) {
            plusGlass = [[DKCompatGlassView alloc] initWithClear:clear];
            objc_setAssociatedObject(bar, &kDKCompatPlusKey, plusGlass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (publishButton.superview == bar) {
            if (plusGlass.superview != bar ||
                [bar.subviews indexOfObjectIdenticalTo:plusGlass] > [bar.subviews indexOfObjectIdenticalTo:publishButton]) {
                [bar insertSubview:plusGlass belowSubview:publishButton];
            }
        } else if (plusGlass.superview != bar) {
            [bar insertSubview:plusGlass atIndex:MIN(1, bar.subviews.count)];
        }
        plusGlass.clear = clear;
        CGRect buttonFrame = [publishButton convertRect:publishButton.bounds toView:bar];
        CGFloat baseDiameter = MIN(CGRectGetWidth(buttonFrame), CGRectGetHeight(buttonFrame));
        CGFloat plusScale = MAX(0.60, MIN(1.25, DKAdjustValue(DKKeyGlassTabBarPlusSize) / 100.0));
        CGFloat diameter = baseDiameter * plusScale;
        CGRect disc = CGRectMake(CGRectGetMidX(buttonFrame) - diameter / 2.0,
                                 CGRectGetMidY(buttonFrame) - diameter / 2.0, diameter, diameter);
        DKCompatUpdateGeometry(plusGlass, disc, diameter / 2.0);
        plusGlass.layer.masksToBounds = YES;
    } else if (plusGlass) {
        [plusGlass removeFromSuperview];
        objc_setAssociatedObject(bar, &kDKCompatPlusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%group DKCompatGlassHooks
%hook AWEFeedTopBarContainer
- (void)layoutSubviews { %orig; DKCompatApplyTopBar((UIView *)self); }
- (void)didMoveToWindow { %orig; if (((UIView *)self).window) DKCompatApplyTopBar((UIView *)self); }
%end
%hook AWENormalModeTabBar
- (void)layoutSubviews { %orig; DKCompatApplyBottomBar((UIView *)self); }
- (void)didMoveToWindow { %orig; if (((UIView *)self).window) DKCompatApplyBottomBar((UIView *)self); }
%end
%end

%ctor {
    if (@available(iOS 14.0, *)) {
        if (!DKGlassOSAvailable()) {
            // Enable compatibility glass on first install; preserve explicit user choices.
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            if (![defaults objectForKey:DKKeyTopBarGlass]) {
                [defaults setBool:YES forKey:DKKeyTopBarGlass];
            }
            if (![defaults objectForKey:DKKeyGlassTabBar]) {
                [defaults setBool:YES forKey:DKKeyGlassTabBar];
            }
            [defaults synchronize];
            %init(DKCompatGlassHooks);
        }
    }
}

// Called by the shared settings callback so iOS 18 sliders update immediately.
void DKCompatGlassRefreshBottomBar(void) {
    UIView *bar = gDKCompatBottomBar;
    if (!bar) return;
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
}
