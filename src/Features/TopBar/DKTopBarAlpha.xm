// DKTopBarAlpha.xm — 首页顶栏整体透明度：用半透明 mask 淡出，不改 alpha 以保留 0% 时的点击命中。

#import "DKTopBarAlpha.h"
#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

static NSHashTable<UIView *> *gDKTopBars;

CGFloat DKTopBarAlphaFactor(void) {
    return DKPrefFraction(DKKeyTopBarAlpha, 100);
}

static void DKTopBarAlphaApply(UIView *container) {
    if (!gDKTopBars) gDKTopBars = [NSHashTable weakObjectsHashTable];
    [gDKTopBars addObject:container];
    // mask 外扩容器尺寸，覆盖越出容器的槽位内层与红点。
    DKAdjustFade(container, DKTopBarAlphaFactor(), container.bounds.size);
}

void DKTopBarAlphaRefresh(void) {
    for (UIView *container in gDKTopBars.allObjects) DKTopBarAlphaApply(container);
}

NSString *DKTopBarAlphaStatus(void) {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"顶栏透明度=%.0f%%  已见顶栏容器=%lu\n", DKTopBarAlphaFactor() * 100.0,
        (unsigned long)gDKTopBars.allObjects.count];
    for (UIView *container in gDKTopBars.allObjects) {
        [out appendFormat:@"  %@ frame=%@ hidden=%d alpha=%.2f 淡出=%.2f 在窗口=%@\n",
            NSStringFromClass(container.class), NSStringFromCGRect(container.frame), container.isHidden,
            container.alpha, DKAdjustFadeFactor(container), container.window ? @"是" : @"否"];
    }
    return out;
}

%hook AWEFeedTopBarContainer

- (void)layoutSubviews {
    %orig;
    DKTopBarAlphaApply(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKTopBarAlphaApply(self);
}

%end
