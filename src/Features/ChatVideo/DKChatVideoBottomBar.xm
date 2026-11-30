// DKChatVideoBottomBar.xm — 作品详情页底栏移除（好友页/搜索页/用户作品页）及视频全屏下的底栏背景透明化。
// 评论输入栏显隐归 DKCommentBottomBar 统一接管，本文件只写它的 backgroundColor 与 opaque。

#import "DouyinHeaders.h"
#import "DKVideoFullscreen.h"
#import "DKUtils.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import <objc/runtime.h>
#import <math.h>

static char kBarOrigBGKey;
static char kBarOrigOpaqueKey;

static const CGFloat kDKBarTolerance = 0.5;

static BOOL DKShouldHideDetailBottomBar(void) {
    return DKPrefBool(DKKeyDetailHideBottomBar);
}

static AWEAwemeIMDetailTableViewController *DKFindIMDetailController(UIViewController *vc) {
    static Class imDetailCls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        imDetailCls = NSClassFromString(@"AWEAwemeIMDetailTableViewController");
    });
    for (int i = 0; vc && i < 10; i++) {
        if (imDetailCls && [vc isKindOfClass:imDetailCls]) return (AWEAwemeIMDetailTableViewController *)vc;
        vc = vc.parentViewController;
    }
    return nil;
}

static void DKApplyBarBackground(UIView *view, BOOL clear) {
    if (!view) return;
    id orig = objc_getAssociatedObject(view, &kBarOrigBGKey);

    if (clear) {
        if (!orig) {
            objc_setAssociatedObject(view, &kBarOrigBGKey,
                                     view.backgroundColor ?: (id)[NSNull null],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view, &kBarOrigOpaqueKey,
                                     @(view.opaque),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![view.backgroundColor isEqual:[UIColor clearColor]]) {
            view.backgroundColor = [UIColor clearColor];
        }
        if (view.opaque) view.opaque = NO;
        return;
    }

    if (orig) {
        view.backgroundColor = (orig == [NSNull null]) ? nil : (UIColor *)orig;
        NSNumber *opaque = objc_getAssociatedObject(view, &kBarOrigOpaqueKey);
        if (opaque) view.opaque = opaque.boolValue;
        objc_setAssociatedObject(view, &kBarOrigBGKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kBarOrigOpaqueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

#pragma mark - 底栏移除

%hook AWEAwemeDetailTableViewController

- (BOOL)canShowFixedBottomBar {
    if (DKShouldHideDetailBottomBar()) return NO;
    return %orig;
}

- (void)setBottomBarHidden:(BOOL)hidden {
    if (DKShouldHideDetailBottomBar()) hidden = YES;
    %orig(hidden);
}

%end

%hook AWEAwemeIMDetailTableViewController

- (void)setBottomBarHidden:(BOOL)hidden {
    if (DKShouldHideDetailBottomBar()) hidden = YES;
    %orig(hidden);
}

%end

// 协调器挂载私信快捷回复栏时不经过 setBottomBarHidden:，更新完成后经同一入口隐藏；
// 之后的原生显隐请求由详情控制器的 setBottomBarHidden: 统一改写为隐藏。
%hook AWEAwemeDetailBottomBarCoordinator

- (void)updateBottomBarWithAweme:(id)aweme updateTiming:(long long)timing {
    %orig;
    if (DKShouldHideDetailBottomBar()
        && [self.activeBottomBarController isKindOfClass:%c(AWEImBottomInputViewBarController)]) {
        [self setBottomBarHidden:YES];
    }
}

%end

#pragma mark - 好友页快捷回复栏

%hook AWEIMFeedVideoQuickReplayInputViewController

- (void)viewDidLayoutSubviews {
    %orig;

    BOOL clear = DKVideoFullscreenOn() || DKShouldHideDetailBottomBar();
    DKApplyBarBackground(self.view, clear);

    if (DKShouldHideDetailBottomBar()) {
        AWEAwemeIMDetailTableViewController *detail = DKFindIMDetailController(self);
        if (detail) [detail setBottomBarHidden:YES];
    }
}

%end

#pragma mark - 搜索页评论输入栏（仅背景，显隐归 DKCommentBottomBar 统一接管）

static BOOL DKColorIsOpaque(UIColor *color) {
    return color && CGColorGetAlpha(color.CGColor) >= 0.98;
}

static BOOL DKViewFillsSuperview(UIView *view) {
    UIView *parent = view.superview;
    if (!parent) return NO;

    CGRect frame = view.frame;
    CGRect bounds = parent.bounds;
    return fabs(CGRectGetMinX(frame) - CGRectGetMinX(bounds)) <= kDKBarTolerance
        && fabs(CGRectGetMinY(frame) - CGRectGetMinY(bounds)) <= kDKBarTolerance
        && fabs(CGRectGetWidth(frame) - CGRectGetWidth(bounds)) <= kDKBarTolerance
        && fabs(CGRectGetHeight(frame) - CGRectGetHeight(bounds)) <= kDKBarTolerance;
}

// 不透明底色画在内层铺满父视图的纯 UIView 上；已接管视图优先按标记复用。
static UIView *DKBarFillView(UIView *root, NSUInteger depth) {
    for (UIView *subview in root.subviews) {
        if (objc_getAssociatedObject(subview, &kBarOrigBGKey)) return subview;
        if (!subview.hidden
            && object_getClass(subview) == [UIView class]
            && DKViewFillsSuperview(subview)
            && DKColorIsOpaque(subview.backgroundColor)) {
            return subview;
        }
        if (depth > 0) {
            UIView *match = DKBarFillView(subview, depth - 1);
            if (match) return match;
        }
    }
    return nil;
}

// 视频全屏开启时清除底栏底色（底栏移除态已整体隐藏，不参与判定）。
static void DKApplyDetailBarTransparency(AWECommentInputBackgroundView *bar) {
    BOOL clear = DKVideoFullscreenOn();
    UIView *fill = DKBarFillView(bar, 1);
    if (fill) DKApplyBarBackground(fill, clear);
}

%hook AWECommentInputBackgroundView

// 该视图布局较少，兼挂 didMoveToWindow 覆盖进栈首帧。
- (void)didMoveToWindow {
    %orig;
    DKApplyDetailBarTransparency(self);
}

- (void)layoutSubviews {
    %orig;
    DKApplyDetailBarTransparency(self);
}

%end

#pragma mark - 协调器整块底色

// 协调器每次按作品更新底栏都经此重写底栏下方整块底色的颜色；视频全屏开启时在写入后清为透明，关闭后还原。
%group DKDetailBarFillBackgroundHook

%hook AWEAwemeDetailBottomBarCoordinator

- (void)updateBottomBarBackgroundViewWithBottomBarView:(UIView *)bottomBarView {
    %orig;
    DKApplyBarBackground(self.bottomBarBackgroundView, DKVideoFullscreenOn());
}

%end

%end

#pragma mark - 设置项注册

%ctor {
    %init;
    Class coordinatorClass = NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator");
    if (class_getInstanceMethod(coordinatorClass, @selector(updateBottomBarBackgroundViewWithBottomBarView:))
        && class_getInstanceMethod(coordinatorClass, @selector(bottomBarBackgroundView))) {
        %init(DKDetailBarFillBackgroundHook);
    }

    DKSettingsRegister(DKKeyDetailHideBottomBar, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDetailHideBottomBar, @"作品详情页底栏移除",
                            @"好友页、搜索页、用户作品页统一隐藏底部输入栏并禁止点击");
    });
}
