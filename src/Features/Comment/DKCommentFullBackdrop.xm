// DKCommentFullBackdrop.xm — 全屏评论区把上一页视图垫回转场舞台做视频底，并关闭内嵌画中画与补播循环。

#import "DouyinHeaders.h"
#import "DKVideoFullscreen.h"

#import <objc/runtime.h>

static char kDKBackdropPageKey;   // 全屏容器 → 垫回去的那一页的 view
static char kDKPanelColorKey;     // 全屏容器 view → 原底色（NSNull 表示原本就是 nil）

static NSUInteger gPiPGateHits = 0;
static NSUInteger gLoopResumeHits = 0;
static NSUInteger gPauseHits = 0;

static NSString *gLastResumeTrace = nil;

// 用弱引用而非计数跟踪在屏全屏容器，避免交互式返回取消导致 viewDidAppear: 失配。
static __weak UIViewController *gFullPanel = nil;
// 全局 setBackgroundColor: 快速短路标志，避免在热路径读取 __weak 引用。
static BOOL gBackdropAttached = NO;

NSString *DKCommentPiPGateStats(void) {
    return [NSString stringWithFormat:@"内嵌画中画闸门已关=%lu 次", (unsigned long)gPiPGateHits];
}

NSString *DKCommentLoopResumeStats(void) {
    return [NSString stringWithFormat:@"全屏评论区补播=%lu 次  期间主播放器 pause=%lu 次  最近一次: %@",
            (unsigned long)gLoopResumeHits, (unsigned long)gPauseHits,
            gLastResumeTrace ?: @"(还没发生过)"];
}

BOOL DKCommentFullPanelOnScreen(void) {
    return gFullPanel != nil;
}

static UIViewController *DKPageBelowPanel(UIViewController *panel) {
    NSArray<UIViewController *> *stack = panel.navigationController.viewControllers;
    NSUInteger index = [stack indexOfObject:panel];
    return (index == NSNotFound || index == 0) ? nil : stack[index - 1];
}

static void DKAttachBackdrop(UIViewController *panel) {
    if (!DKCommentFreezeOn() || objc_getAssociatedObject(panel, &kDKBackdropPageKey)) return;

    UIView *panelView = panel.viewIfLoaded;
    UIView *wrapper = panelView.superview;   // 承载本页的 wrapper
    UIView *stage = wrapper.superview;       // 导航的转场舞台
    UIView *page = DKPageBelowPanel(panel).viewIfLoaded;
    // 仅接管仍在导航栈内且已被摘离层级的上一页；垫回导航转场舞台避免触发 VC 层级校验异常。
    if (!stage || !page || page.superview) return;

    [stage insertSubview:page belowSubview:wrapper];
    objc_setAssociatedObject(panel, &kDKBackdropPageKey, page,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    objc_setAssociatedObject(panelView, &kDKPanelColorKey,
                             panelView.backgroundColor ?: (id)[NSNull null],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    panelView.backgroundColor = UIColor.clearColor;
    panelView.opaque = NO;
    gBackdropAttached = YES;
}

static void DKDetachBackdrop(UIViewController *panel) {
    UIView *page = objc_getAssociatedObject(panel, &kDKBackdropPageKey);
    if (!page) return;
    gBackdropAttached = NO;

    UIView *panelView = panel.viewIfLoaded;
    id baseline = objc_getAssociatedObject(panelView, &kDKPanelColorKey);
    if (baseline) {
        UIColor *color = (baseline == [NSNull null]) ? nil : (UIColor *)baseline;
        panelView.backgroundColor = color;
        panelView.opaque = color && CGColorGetAlpha(color.CGColor) >= 0.99;
        objc_setAssociatedObject(panelView, &kDKPanelColorKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    [page removeFromSuperview];
    objc_setAssociatedObject(panel, &kDKBackdropPageKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 垫底期间拦截外观切换对全屏容器写回的不透明底色，并更新恢复基线。
%hook UIView

- (void)setBackgroundColor:(UIColor *)color {
    if (gBackdropAttached && color && CGColorGetAlpha(color.CGColor) >= 0.99
        && objc_getAssociatedObject(self, &kDKPanelColorKey)) {
        objc_setAssociatedObject(self, &kDKPanelColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig(UIColor.clearColor);
        return;
    }
    %orig;
}

%end

%hook AWECommentFullScreenContainerViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    // 转场结束后垫回上一页；交互式返回取消时会再次触发，与 viewWillDisappear: 对称。
    gFullPanel = self;
    DKAttachBackdrop(self);
    // 先更新 gFullPanel 再同步弹幕，使全屏态恢复原生隐藏。
    DKCommentDanmakuSyncForFullPanel();
}

- (void)viewWillDisappear:(BOOL)animated {
    // 必须早于 %orig：pop 后 UIKit 会将上一页放回其 wrapper，须先摘除还原。
    gFullPanel = nil;
    DKDetachBackdrop(self);
    DKCommentDanmakuSyncForFullPanel();
    %orig;
}

%end

// 关闭全屏评论内嵌画中画入口，使主播放器留在原视频页继续播放。
%hook AWEPlayInteractionCommentPanelController

- (BOOL)enableShowInnerPiPWhenFullScreen {
    if (!DKCommentFreezeOn()) return %orig;

    gPiPGateHits++;
    return NO;
}

%end

// 关闭画中画后主播放器留在原地播放，全屏评论态播完后原生不续播；
// 需调用 play 而非 replay（replay 会重发被否决的下一轮循环事件）。
%hook AWEPlayVideoViewController

- (void)playerWillLoopPlaying:(id)player {
    %orig;
    if (!DKCommentFreezeOn() || !DKCommentFullPanelOnScreen()) return;

    AWEDPlayerViewController_Merge *merge = (AWEDPlayerViewController_Merge *)self.parentViewController;
    if (![merge isKindOfClass:%c(AWEDPlayerViewController_Merge)]) return;

    // 延迟到下一轮 runloop，待原生同步监听结束且仍未播放时再补播。
    __weak AWEDPlayerViewController_Merge *weakMerge = merge;
    dispatch_async(dispatch_get_main_queue(), ^{
        AWEDPlayerViewController_Merge *strongMerge = weakMerge;
        if (!strongMerge || !DKCommentFullPanelOnScreen() || [strongMerge isPlaying]) return;

        gLoopResumeHits++;
        BOOL prevent = [strongMerge shouldPreventPlay];
        BOOL shouldPlay = [strongMerge videoShouldPlay];
        [strongMerge play];

        // 延迟一拍采集播放后的 isPlaying 状态。
        dispatch_async(dispatch_get_main_queue(), ^{
            gLastResumeTrace = [NSString stringWithFormat:
                @"shouldPreventPlay=%@ videoShouldPlay=%@ play 后 isPlaying=%@",
                prevent ? @"YES" : @"NO",
                shouldPlay ? @"YES" : @"NO",
                [weakMerge isPlaying] ? @"YES" : @"NO"];
        });
    });
}

%end

// 仅统计全屏评论期间的 pause 次数用于诊断，不拦截原调用。
%hook AWEDPlayerViewController_Merge

- (void)pause {
    if (DKCommentFreezeOn() && DKCommentFullPanelOnScreen()) gPauseHits++;
    %orig;
}

%end
