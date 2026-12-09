// DKProgressUnderline.xm — 视频全屏开启时遮掉原生进度条底边背景，关闭时恢复原生绘制与显隐。

#import "DKVideoFullscreen.h"
#import "DouyinHeaders.h"
#import "DKPlaybackOverlay.h"
#import "DKViewAdjust.h"

static NSHashTable<AWEDProgressStateChangeContainer *> *gDKUnderlineStates;
static NSHashTable<AWEDProgressFeedContainer *> *gDKUnderlineFeeds;
static NSHashTable<UIView *> *gDKUnderlineViews;
static NSMapTable<UIView *, UIView *> *gDKPureUnderlines;

static UIView *DKPureProgressUnderline(UIView *container) {
    Class sliderClass = NSClassFromString(@"AWEFeedProgressSlider");
    Class coreClass = NSClassFromString(@"AWEDProgressCoreContainer");
    for (UIView *view in container.subviews) {
        if (![view isKindOfClass:sliderClass]) continue;
        AWEDProgressCoreContainer *core = (id)[(AWEFeedProgressSlider *)view progressSliderDelegate];
        if (![core isKindOfClass:coreClass] || ![core respondsToSelector:@selector(stateChangeContainer)]) continue;
        AWEDProgressStateChangeContainer *state = [core stateChangeContainer];
        if (![state respondsToSelector:@selector(progressSliderUnderView)]) continue;
        UIView *underline = [state progressSliderUnderView];
        if (underline.superview == container) return underline;
    }
    return nil;
}

void DKProgressUnderlineLayoutPureContainer(UIView *container) {
    UIView *previous = [gDKPureUnderlines objectForKey:container];
    UIView *underline = DKPlaybackOverlayIsPureControl(container) ? DKPureProgressUnderline(container) : nil;
    if (previous != underline) {
        DKAdjustClearBackground(previous, NO);
        if (underline) [gDKPureUnderlines setObject:underline forKey:container];
        else [gDKPureUnderlines removeObjectForKey:container];
    }
    DKAdjustClearBackground(underline, DKVideoFullscreenOn());
}

void DKProgressUnderlineRefresh(void) {
    for (AWEDProgressFeedContainer *feed in gDKUnderlineFeeds.allObjects) {
        [feed progressSliderUnderView];
    }
    for (UIView *view in gDKUnderlineViews.allObjects) {
        DKAdjustFade(view, DKVideoFullscreenOn() ? 0 : 1, CGSizeZero);
    }
    for (AWEDProgressStateChangeContainer *state in gDKUnderlineStates.allObjects) {
        [state updateProgressSliderUnderView];
    }
    for (UIView *container in gDKPureUnderlines.keyEnumerator.allObjects) {
        DKProgressUnderlineLayoutPureContainer(container);
    }
}

%group DKProgressUnderlineStateHooks
%hook AWEDProgressStateChangeContainer

- (void)updateProgressSliderUnderView {
    [gDKUnderlineStates addObject:self];
    %orig;
    if (DKVideoFullscreenOn()) [self progressSliderUnderView].hidden = YES;
}

%end
%end

%group DKProgressUnderlineFeedHooks
%hook AWEDProgressFeedContainer

- (UIView *)progressSliderUnderView {
    UIView *view = %orig;
    [gDKUnderlineFeeds addObject:self];
    if (view) {
        [gDKUnderlineViews addObject:view];
        // 背景创建后即遮掉绘制，原生后续改色和显隐仍可照常执行。
        DKAdjustFade(view, DKVideoFullscreenOn() ? 0 : 1, CGSizeZero);
    }
    return view;
}

%end
%end

%ctor {
    gDKPureUnderlines = [NSMapTable weakToWeakObjectsMapTable];
    Class feed = NSClassFromString(@"AWEDProgressFeedContainer");
    if ([feed instancesRespondToSelector:@selector(progressSliderUnderView)]) {
        gDKUnderlineFeeds = [NSHashTable weakObjectsHashTable];
        gDKUnderlineViews = [NSHashTable weakObjectsHashTable];
        %init(DKProgressUnderlineFeedHooks);
    }
    Class state = NSClassFromString(@"AWEDProgressStateChangeContainer");
    if ([state instancesRespondToSelector:@selector(updateProgressSliderUnderView)]
        && [state instancesRespondToSelector:@selector(progressSliderUnderView)]) {
        gDKUnderlineStates = [NSHashTable weakObjectsHashTable];
        %init(DKProgressUnderlineStateHooks);
    }
}
