// DKTabBarBackdrop.xm — 视频全屏时的原生底栏背景透明（透明 mask），玻璃底栏开启时交由玻璃接管。

#import "DKTabBarBackdrop.h"
#import "DKGlassTabBar.h"
#import "DKGlassGuard.h"
#import "DKVideoFullscreen.h"
#import "DKViewAdjust.h"
#import "DouyinHeaders.h"

#import <objc/runtime.h>

static const char *const kDKBackdropIvars[] = {
    "_backgroundView", "_awe_blurView", "_skinContainerView", "_separatorLine",
};
static const NSUInteger kDKBackdropIvarCount = sizeof(kDKBackdropIvars) / sizeof(kDKBackdropIvars[0]);

static __weak AWENormalModeTabBar *gBackdropBar;
static BOOL gBackdropScheduled;

static UIView *DKBackdropView(id object, const char *name) {
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || type[0] != '@') return nil;
    id value = object_getIvar(object, ivar);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static BOOL DKBackdropShouldHide(void) {
    // iOS 18–25 compatibility glass is drawn over the original tab bar.
    // Hide the native blur/backdrop while that renderer owns the surface;
    // otherwise two independent blur layers make the glass look milky.
    BOOL compatibilityGlassOwnsSurface = DKGlassTabBarActive() && !DKGlassOSAvailable();
    return compatibilityGlassOwnsSurface || (!DKGlassTabBarActive() && DKVideoFullscreenOn());
}

static void DKBackdropApply(AWENormalModeTabBar *bar) {
    if (!bar) return;
    gBackdropBar = bar;
    CGFloat factor = DKBackdropShouldHide() ? 0.0 : 1.0;
    for (NSUInteger i = 0; i < kDKBackdropIvarCount; i++) {
        UIView *view = DKBackdropView(bar, kDKBackdropIvars[i]);
        DKAdjustFade(view, factor, view.bounds.size);
    }
}

void DKTabBarBackdropSetNeedsUpdate(void) {
    if (gBackdropScheduled) return;
    gBackdropScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gBackdropScheduled = NO;
        DKBackdropApply(gBackdropBar);
    });
}

NSString *DKTabBarBackdropStatus(void) {
    AWENormalModeTabBar *bar = gBackdropBar;
    NSMutableString *out = [NSMutableString string];
    if (!bar) {
        [out appendString:@"还没有见到抖音底栏\n"];
        return out;
    }
    BOOL glass = DKGlassTabBarActive();
    BOOL fullscreen = DKVideoFullscreenOn();
    id progress = nil;
    @try {
        progress = [bar valueForKey:@"awe_lightModeProgress"];
    } @catch (__unused NSException *exception) {
    }
    [out appendFormat:@"玻璃底栏=%@ 视频全屏=%@ → 背景=%@  明暗进度=%@\n",
        glass ? @"开" : @"关", fullscreen ? @"开" : @"关",
        glass ? @"玻璃接管" : (DKBackdropShouldHide() ? @"透明" : @"原生"), progress ?: @"-"];
    for (NSUInteger i = 0; i < kDKBackdropIvarCount; i++) {
        UIView *view = DKBackdropView(bar, kDKBackdropIvars[i]);
        if (!view) {
            [out appendFormat:@"  %s = nil\n", kDKBackdropIvars[i]];
            continue;
        }
        [out appendFormat:@"  %s = %@ alpha=%.2f hidden=%d 本模块透明=%@ 背景色=%@\n", kDKBackdropIvars[i],
            NSStringFromClass(view.class), view.alpha, view.isHidden,
            DKAdjustFadeFactor(view) < 0.5 ? @"是" : @"否", view.backgroundColor ?: @"nil"];
    }
    return out;
}

%hook AWENormalModeTabBar

- (void)layoutSubviews {
    %orig;
    DKBackdropApply(self);
}

%end
