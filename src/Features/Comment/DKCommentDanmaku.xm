// DKCommentDanmaku.xm — 半屏评论区可见时保持弹幕显示，iPad 分栏时保持弹幕记录宽度。

#import "DouyinHeaders.h"
#import "DKCommentGlass.h"
#import "DKVideoFullscreen.h"

#import <math.h>

// 全屏进出时宿主不再重写 alpha，记录该视图用于主动切换。
static __weak UIView *gDanmakuView = nil;
static NSUInteger gKeepHits = 0;
static NSUInteger gStageKeepHits = 0;
static NSUInteger gLayoutKeepHits = 0;

NSString *DKCommentDanmakuStats(void) {
    UIView *view = gDanmakuView;
    return [NSString stringWithFormat:@"弹幕接管=%lu 次  当前 alpha=%@  分栏保持渲染宽度=%lu 次  分栏跳过弹幕重排=%lu 轮",
            (unsigned long)gKeepHits,
            view ? [NSString stringWithFormat:@"%.2f", view.alpha] : @"(未接管过)",
            (unsigned long)gStageKeepHits, (unsigned long)gLayoutKeepHits];
}

// 仅在半屏评论面板可见时保持弹幕显示。
static BOOL DKShouldKeepDanmaku(void) {
    if (!DKCommentFreezeOn() || DKCommentFullPanelOnScreen()) return NO;

    UIView *slot = DKCommentGlassCurrentSlot();
    return slot.window != nil && !slot.hidden;
}

void DKCommentDanmakuSyncForFullPanel(void) {
    UIView *view = gDanmakuView;
    if (!view) return;

    CGFloat wanted = DKShouldKeepDanmaku() ? 1.0 : 0.0;
    if (fabs(view.alpha - wanted) > 0.01) view.alpha = wanted;
}

%hook DDanmakuPlayerView

- (void)setAlpha:(CGFloat)alpha {
    // 仅拦截半屏评论可见时的置透明写入，其余场景放行。
    if (alpha >= 0.01 || !DKShouldKeepDanmaku()) {
        %orig;
        return;
    }

    gDanmakuView = self;
    gKeepHits++;
    %orig(1.0);
}

%end

// 仅匹配 iPad 满窗宽原地收窄宽度的分栏变化，旋转、多任务缩放与非满宽播放器放行。
static BOOL DKSplitKeepsDanmakuWidth(UIWindow *window, CGRect previous, CGRect next) {
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad || !window) return NO;
    if (!DKCommentFreezeOn() || DKCommentFullPanelOnScreen()) return NO;

    CGFloat windowWidth = CGRectGetWidth(window.bounds);
    return CGRectGetWidth(next) < CGRectGetWidth(previous) - 0.5
        && fabs(CGRectGetWidth(previous) - windowWidth) <= 0.5
        && fabs(CGRectGetHeight(next) - CGRectGetHeight(previous)) <= 0.5
        && CGPointEqualToPoint(next.origin, previous.origin);
}

%hook AWEDanmakuFeedController

// viewDidLayoutSubviews 只经这个 getter 读记录；分栏期间报告「未变化」，记录保持原宽。
- (CGRect)lastDanmakuContainerBounds {
    CGRect last = %orig;
    UIView *host = self.danmakuContainerView.superview;
    if (!host || !DKSplitKeepsDanmakuWidth(host.window, last, host.bounds)) return last;
    gLayoutKeepHits++;
    return host.bounds;
}

%end

%hook DDanmakuRenderEngine

- (void)setFrame:(CGRect)frame {
    CGRect current = self.frame;
    if (DKSplitKeepsDanmakuWidth(self.view.window, current, frame)) {
        gStageKeepHits++;
        frame.size.width = CGRectGetWidth(current);
    }
    %orig(frame);
}

%end
