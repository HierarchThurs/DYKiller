// DKVideoGeometry.xm — 全局唯一的 UIView setFrame: 拦截点与「视频全屏」开关注册处。

#import "DouyinHeaders.h"
#import "DKVideoFullscreen.h"
#import "DKDoubleColumnFeed.h"
#import "DKPlaybackOverlay.h"
#import "DKTabBarBackdrop.h"
#import "DKTabBarPageImmersion.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <math.h>

// 达到该高宽比的竖屏视频才拉满整屏，避免横屏与低比例竖屏过裁。
static const CGFloat kDKFullscreenMinAspect = 1.70;
static const long long kDKAwemeTypeImage = 68;
// @3x 像素对齐容差。
static const CGFloat kDKGeometryTolerance = 0.5;
static void (*gRestoreHooks[4])(void);
static NSUInteger gRestoreCount = 0;

BOOL DKVideoFullscreenOn(void) {
    return DKPrefBool(DKKeyVideoFullscreen);
}

BOOL DKCommentFreezeOn(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyCommentGlass);
}

void DKVideoFullscreenRegisterRestore(void (*restore)(void)) {
    if (!restore || gRestoreCount >= sizeof(gRestoreHooks) / sizeof(gRestoreHooks[0])) return;
    gRestoreHooks[gRestoreCount++] = restore;
}

#pragma mark - 类缓存

static Class DKMergeClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEDPlayerViewController_Merge"); });
    return cls;
}

static Class DKPlayInteractionClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEPlayInteractionViewController"); });
    return cls;
}

#pragma mark - 视频容器的钉位目标

// 仅对比例达标的竖屏视频拉满；其余保持容器自然满幅。
static BOOL DKMergeCanCoverScreen(AWEDPlayerViewController_Merge *merge) {
    if (![merge isKindOfClass:DKMergeClass()]) return NO;

    AWEAwemeModel *model = merge.model;
    if (model.awemeType == kDKAwemeTypeImage) return NO;
    if (merge.hasInlandscape) return NO;
    if ([merge respondsToSelector:@selector(isInLandscapeFeedStatus)]
        && [merge isInLandscapeFeedStatus]) {
        return NO;
    }

    AWEVideoModel *video = model.video;
    double width = video.width.doubleValue;
    double height = video.height.doubleValue;
    return width <= 0.0
        || height <= 0.0
        || (height / width) >= kDKFullscreenMinAspect;
}

// 视频容器目标 frame：全屏且比例达标时拉满 Cell 满高，其余情况钉在父视图自然满幅以抑制评论区缩窗。
// model 晚于 frame 绑定时由 DKVideoPageChrome.xm 的 willDisplay 补正。
CGRect DKVideoContainerTargetFrame(UIView *view) {
    if (!DKVideoFullscreenOn() && !DKCommentFreezeOn()) return CGRectNull;

    // 仅作用于主窗口，排除画中画与横屏浮层窗口（入窗前 window 为 nil 的评论画中画另由
    // DKCommentFullBackdrop.xm 拦截）。
    UIWindow *window = view.window;
    if (window && window.windowLevel != UIWindowLevelNormal) return CGRectNull;

    UIView *parent = view.superview;
    CGFloat width = CGRectGetWidth(parent.bounds);
    CGFloat height = CGRectGetHeight(parent.bounds);
    if (width <= 0.0 || height <= 0.0) return CGRectNull;

    if (DKVideoFullscreenOn()
        && DKMergeCanCoverScreen((AWEDPlayerViewController_Merge *)view.nextResponder)) {
        CGFloat full = DKFullCellHeight(view);
        if (full > height) height = full;
    }
    return CGRectMake(0.0, 0.0, width, height);
}

BOOL DKRectsClose(CGRect lhs, CGRect rhs) {
    return fabs(CGRectGetMinX(lhs) - CGRectGetMinX(rhs)) <= kDKGeometryTolerance
        && fabs(CGRectGetMinY(lhs) - CGRectGetMinY(rhs)) <= kDKGeometryTolerance
        && fabs(CGRectGetWidth(lhs) - CGRectGetWidth(rhs)) <= kDKGeometryTolerance
        && fabs(CGRectGetHeight(lhs) - CGRectGetHeight(rhs)) <= kDKGeometryTolerance;
}

// 统计拦下的非原点位移写入（评论区缩放平移）。
static NSUInteger gMoveWrites = 0;

NSString *DKVideoContainerMoveStats(void) {
    return [NSString stringWithFormat:@"挪动写入被拦=%lu", (unsigned long)gMoveWrites];
}

// 全局 setFrame: 热路径：仅做一次 nextResponder 与最多两次类型判断。
// 按写入方归属控制器分派：Merge 视频容器走钉位目标，PlayInteraction HUD 走 HUD 钉位。
// 在写入阶段直接修正而非布局后补正，避免出现可见跳动。
static CGRect DKAdjustFrame(UIView *view, CGRect frame) {
    UIResponder *owner = view.nextResponder;
    if (!owner) return CGRectNull;

    if ([owner isKindOfClass:DKMergeClass()]) {
        CGRect target = DKVideoContainerTargetFrame(view);
        if (CGRectIsNull(target) || DKRectsClose(frame, target)) return CGRectNull;
        if (fabs(CGRectGetMinX(frame)) > kDKGeometryTolerance
            || fabs(CGRectGetMinY(frame)) > kDKGeometryTolerance) {
            gMoveWrites++;
        }
        return target;
    }
    if ([owner isKindOfClass:DKPlayInteractionClass()]) {
        return DKFeedHUDAdjustFrame(view, frame);
    }
    return CGRectNull;
}

#pragma mark - 全局 UIView 钩子

%hook UIView

- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DKAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    %orig(adjusted);
}

%end

#pragma mark - 设置项注册

%ctor {
    DKSettingsRegister(DKKeyVideoFullscreen, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(
            DKKeyVideoFullscreen,
            @"视频全屏",
            @"首页、朋友页、好友聊天页、搜索页、用户作品页统一铺满整屏；"
            @"其他比例视频的原生背景延伸至底栏，文案与进度条保持原位；"
            @"底栏、清屏模式与长按倍速提示的背景透明，按钮与文字悬浮在画面上"
        );
        return DKSettingsOnChange(item, ^{
            DKTabBarBackdropSetNeedsUpdate();
            DKTabBarPageImmersionSetNeedsUpdate();
            DKDoubleColumnImmersionSetNeedsUpdate();
            DKPlaybackOverlayRefresh();
            DKProgressUnderlineRefresh();
            if (DKVideoFullscreenOn()) return;
            for (NSUInteger i = 0; i < gRestoreCount; i++) gRestoreHooks[i]();
        });
    });
}
