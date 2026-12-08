// DKCommentBottomBar.xm — 评论常驻输入栏的显示/隐藏/移除，并统一接管作品详情页底栏显隐。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import "DKCommentGlass.h"
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>

static char kViewManagedKey;
static char kViewSuppressedKey;
static char kViewOriginalAlphaKey;
static char kViewOriginalHiddenKey;
static char kViewOriginalInteractionKey;
static char kViewOriginalAccessibilityKey;

static char kCommentEditingKey;
static char kCommentVisibleKey;

static char kListNativeContentInsetKey;
static char kListNativeIndicatorInsetKey;
static char kListApplyingContentInsetKey;
static char kListApplyingIndicatorInsetKey;
static char kListStretchedKey;

static id gTextViewBeginEditingObserver;
static id gTextViewEndEditingObserver;
static NSHashTable *gDetailInputBackgroundViews;
static BOOL gDetailBarFillAvailable;
// 底栏视图 → 输入控制器 → 详情根视图 → 详情控制器。
static const NSUInteger kDKDetailControllerResponderLimit = 4;

// 开始编辑时记录 textView 与评论控制器：回复输入页会移出原层级，结束编辑时按对象比对而非回查层级。
static __weak UIView *gEditingTextView;
static __weak AWECommentContainerViewController *gEditingController;

static NSString *const kDKEmoticonPanelClass = @"AWEIMEmoticonPanelContainerView";

static DKDisplayMode DKCommentBarMode(void) {
    return DKPrefDisplayMode(DKKeyCommentReplyBottomBarMode);
}

static BOOL DKReadBoolSelector(id object, SEL selector) {
    if (!object || ![object respondsToSelector:selector]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

static Class DKCommentInputContainerClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AWECommentInputViewSwiftImpl.CommentInputContainerView");
    });
    return cls;
}

static BOOL DKCommentControllerIsStandard(AWECommentContainerViewController *controller) {
    if (!controller) return NO;
    if (DKReadBoolSelector(controller, NSSelectorFromString(@"isLandscape"))) return NO;
    if (DKReadBoolSelector(controller, NSSelectorFromString(@"isEmbeddedVC"))) return NO;
    if (DKReadBoolSelector(controller, NSSelectorFromString(@"isEmbeddedLandscape"))) return NO;
    return YES;
}

static AWECommentContainerViewController *DKCommentControllerForView(UIView *view) {
    if (!view) return nil;

    UIResponder *responder = view;
    for (NSUInteger i = 0; responder && i < 40; i++) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            UIViewController *controller = (UIViewController *)responder;
            for (NSUInteger depth = 0; controller && depth < 12; depth++) {
                if ([controller isKindOfClass:%c(AWECommentContainerViewController)]) {
                    return (AWECommentContainerViewController *)controller;
                }
                controller = controller.parentViewController;
            }
        }
        responder = responder.nextResponder;
    }
    return nil;
}

static UIView *DKCommentInputContainer(AWECommentContainerViewController *controller) {
    Class inputClass = DKCommentInputContainerClass();
    if (!controller || !inputClass || !controller.isViewLoaded) return nil;

    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:inputClass]) return subview;
    }
    return nil;
}

static BOOL DKViewIsDescendantOfView(UIView *view, UIView *ancestor) {
    for (UIView *candidate = view; candidate; candidate = candidate.superview) {
        if (candidate == ancestor) return YES;
    }
    return NO;
}

// 切换表情面板会触发 textView 结束编辑但仍在输入流程中，若容器内存在可见表情面板则不抑制输入容器。
static BOOL DKContainsVisibleEmoticonPanel(UIView *view, NSUInteger depth) {
    if (!view || depth > 5) return NO;
    for (UIView *subview in view.subviews) {
        if (subview.hidden || subview.alpha < 0.01 || CGRectIsEmpty(subview.bounds)) continue;
        if ([NSStringFromClass(subview.class) isEqualToString:kDKEmoticonPanelClass]) return YES;
        if (DKContainsVisibleEmoticonPanel(subview, depth + 1)) return YES;
    }
    return NO;
}

static BOOL DKCommentBarModeActive(AWECommentContainerViewController *controller, DKDisplayMode mode) {
    if (DKCommentBarMode() != mode || !DKCommentControllerIsStandard(controller)) return NO;
    if (![objc_getAssociatedObject(controller, &kCommentVisibleKey) boolValue]) return NO;
    if ([objc_getAssociatedObject(controller, &kCommentEditingKey) boolValue]) return NO;
    return !DKContainsVisibleEmoticonPanel(DKCommentInputContainer(controller), 0);
}

static BOOL DKCommentControllerShouldSuppress(AWECommentContainerViewController *controller) {
    return DKCommentBarModeActive(controller, DKDisplayModeRemove);
}

static BOOL DKCommentControllerShouldFade(AWECommentContainerViewController *controller) {
    return DKCommentBarModeActive(controller, DKDisplayModeHide);
}

static BOOL DKCommentControllerShouldFill(AWECommentContainerViewController *controller) {
    return DKCommentControllerShouldSuppress(controller) || DKCommentControllerShouldFade(controller);
}

#pragma mark - 通用视图状态

static void DKRememberViewState(UIView *view) {
    if (!view || [objc_getAssociatedObject(view, &kViewManagedKey) boolValue]) return;

    objc_setAssociatedObject(view, &kViewOriginalAlphaKey, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalHiddenKey, @(view.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalInteractionKey, @(view.userInteractionEnabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalAccessibilityKey, @(view.accessibilityElementsHidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewManagedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKSuppressView(UIView *view, BOOL setHidden) {
    if (!view) return;
    DKRememberViewState(view);

    if (view.alpha != 0.0) view.alpha = 0.0;
    if (setHidden && !view.hidden) view.hidden = YES;
    if (view.userInteractionEnabled) view.userInteractionEnabled = NO;
    if (!view.accessibilityElementsHidden) view.accessibilityElementsHidden = YES;
    objc_setAssociatedObject(view, &kViewSuppressedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKRestoreView(UIView *view) {
    if (!view || ![objc_getAssociatedObject(view, &kViewManagedKey) boolValue]) return;

    if ([objc_getAssociatedObject(view, &kViewSuppressedKey) boolValue]) {
        NSNumber *alpha = objc_getAssociatedObject(view, &kViewOriginalAlphaKey);
        NSNumber *hidden = objc_getAssociatedObject(view, &kViewOriginalHiddenKey);
        NSNumber *interaction = objc_getAssociatedObject(view, &kViewOriginalInteractionKey);
        NSNumber *accessibility = objc_getAssociatedObject(view, &kViewOriginalAccessibilityKey);
        if (alpha) view.alpha = alpha.doubleValue;
        if (hidden) view.hidden = hidden.boolValue;
        if (interaction) view.userInteractionEnabled = interaction.boolValue;
        if (accessibility) view.accessibilityElementsHidden = accessibility.boolValue;
    }

    objc_setAssociatedObject(view, &kViewOriginalAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalInteractionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewOriginalAccessibilityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewSuppressedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kViewManagedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - 评论列表 inset

static void DKSetListContentInset(AWEListKitMagicCollectionView *collectionView, UIEdgeInsets inset) {
    objc_setAssociatedObject(collectionView, &kListApplyingContentInsetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    collectionView.contentInset = inset;
    objc_setAssociatedObject(collectionView, &kListApplyingContentInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKSetListIndicatorInset(AWEListKitMagicCollectionView *collectionView, UIEdgeInsets inset) {
    objc_setAssociatedObject(collectionView, &kListApplyingIndicatorInsetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    collectionView.scrollIndicatorInsets = inset;
    objc_setAssociatedObject(collectionView, &kListApplyingIndicatorInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 抑制态下将列表 frame 撑满父视图高度，抵消原生预留的输入栏空间；退出回复后原生不再写 frame，须在状态重入时再撑一次。
static BOOL DKStretchCommentListFrame(AWEListKitMagicCollectionView *collectionView, CGRect *frame) {
    if (!collectionView || !frame) return NO;
    if (!DKCommentControllerShouldFill(DKCommentControllerForView(collectionView))) return NO;

    UIView *parent = collectionView.superview;
    CGFloat parentHeight = parent ? CGRectGetHeight(parent.bounds) : 0.0;
    if (parentHeight <= 0.0) return NO;

    CGFloat wanted = parentHeight - CGRectGetMinY(*frame);
    if (wanted <= CGRectGetHeight(*frame) + 0.5) return NO;

    frame->size.height = wanted;
    objc_setAssociatedObject(collectionView, &kListStretchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static void DKApplyCommentListState(AWEListKitMagicCollectionView *collectionView, BOOL forgetState) {
    if (!collectionView) return;

    AWECommentContainerViewController *controller = DKCommentControllerForView(collectionView);
    BOOL fill = DKCommentControllerShouldFill(controller);

    NSValue *nativeContentValue = objc_getAssociatedObject(collectionView, &kListNativeContentInsetKey);
    NSValue *nativeIndicatorValue = objc_getAssociatedObject(collectionView, &kListNativeIndicatorInsetKey);
    if (!nativeContentValue && controller) {
        nativeContentValue = [NSValue valueWithUIEdgeInsets:collectionView.contentInset];
        objc_setAssociatedObject(collectionView, &kListNativeContentInsetKey, nativeContentValue, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!nativeIndicatorValue && controller) {
        nativeIndicatorValue = [NSValue valueWithUIEdgeInsets:collectionView.scrollIndicatorInsets];
        objc_setAssociatedObject(collectionView, &kListNativeIndicatorInsetKey, nativeIndicatorValue, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (fill) {
        UIEdgeInsets contentInset = nativeContentValue ? nativeContentValue.UIEdgeInsetsValue : collectionView.contentInset;
        UIEdgeInsets indicatorInset = nativeIndicatorValue ? nativeIndicatorValue.UIEdgeInsetsValue : collectionView.scrollIndicatorInsets;
        contentInset.bottom = 0.0;
        indicatorInset.bottom = 0.0;
        if (!UIEdgeInsetsEqualToEdgeInsets(collectionView.contentInset, contentInset)) {
            DKSetListContentInset(collectionView, contentInset);
        }
        if (!UIEdgeInsetsEqualToEdgeInsets(collectionView.scrollIndicatorInsets, indicatorInset)) {
            DKSetListIndicatorInset(collectionView, indicatorInset);
        }

        // 回复结束后若宿主未重写 frame，主动补撑列表高度。
        CGRect frame = collectionView.frame;
        if (DKStretchCommentListFrame(collectionView, &frame)
            && !CGRectEqualToRect(collectionView.frame, frame)) {
            collectionView.frame = frame;
        }
    } else {
        if (nativeContentValue && !UIEdgeInsetsEqualToEdgeInsets(collectionView.contentInset, nativeContentValue.UIEdgeInsetsValue)) {
            DKSetListContentInset(collectionView, nativeContentValue.UIEdgeInsetsValue);
        }
        if (nativeIndicatorValue && !UIEdgeInsetsEqualToEdgeInsets(collectionView.scrollIndicatorInsets, nativeIndicatorValue.UIEdgeInsetsValue)) {
            DKSetListIndicatorInset(collectionView, nativeIndicatorValue.UIEdgeInsetsValue);
        }
    }

    // 恢复列表高度不反向写 frame（会和布局引擎打架），只请父视图重排让抖音自己算回去。
    if (!fill && objc_getAssociatedObject(collectionView, &kListStretchedKey)) {
        objc_setAssociatedObject(collectionView, &kListStretchedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [collectionView.superview setNeedsLayout];
    }

    if (forgetState) {
        objc_setAssociatedObject(collectionView, &kListNativeContentInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(collectionView, &kListNativeIndicatorInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void DKRefreshCommentListsInView(UIView *view, BOOL forgetState) {
    if (!view) return;
    if ([view isKindOfClass:%c(AWEListKitMagicCollectionView)]) {
        DKApplyCommentListState((AWEListKitMagicCollectionView *)view, forgetState);
    }
    for (UIView *subview in view.subviews) {
        DKRefreshCommentListsInView(subview, forgetState);
    }
}

#pragma mark - 评论底部渐隐层

// iOS 26+ 底部边缘雾化包含 ScrollEdgeEffectView 本体与 BackdropView 兄弟层，需一并抑制。
static BOOL DKIsScrollEdgeEffectLayer(UIView *view) {
    if (!view) return NO;
    NSString *name = NSStringFromClass(view.class);
    if ([name isEqualToString:@"UIKit.ScrollEdgeEffectView"]) return YES;
    // _TtCC5UIKit20ScrollEdgeEffectView12BackdropView
    return [name containsString:@"ScrollEdgeEffectView"] && [name containsString:@"BackdropView"];
}

static BOOL DKIsBottomCommentEdgeEffect(UIView *view, UIView *containerView) {
    if (!view || !containerView || !DKIsScrollEdgeEffectLayer(view)) return NO;

    CGRect frame = [view convertRect:view.bounds toView:containerView];
    CGRect bounds = containerView.bounds;
    CGFloat tolerance = MAX(1.0 / UIScreen.mainScreen.scale, 0.5);
    BOOL fullWidth = fabs(CGRectGetMinX(frame) - CGRectGetMinX(bounds)) <= tolerance
        && fabs(CGRectGetWidth(frame) - CGRectGetWidth(bounds)) <= tolerance;
    BOOL bottomAligned = fabs(CGRectGetMaxY(frame) - CGRectGetMaxY(bounds)) <= tolerance;
    return fullWidth && bottomAligned;
}

static void DKApplyCommentEdgeEffectsInView(UIView *view, UIView *containerView, BOOL suppress) {
    if (!view) return;
    if (DKIsBottomCommentEdgeEffect(view, containerView)) {
        if (suppress) {
            DKSuppressView(view, YES);
        } else {
            DKRestoreView(view);
        }
    }
    for (UIView *subview in view.subviews) {
        DKApplyCommentEdgeEffectsInView(subview, containerView, suppress);
    }
}

static void DKApplyCommentEdgeEffectState(AWECommentContainerViewController *controller, BOOL suppress) {
    UIViewController *innerController = DKChildControllerNamed(
        controller,
        @"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController"
    );
    if (!innerController.isViewLoaded) return;
    DKApplyCommentEdgeEffectsInView(innerController.view, innerController.view, suppress);
}

#pragma mark - 详情页底层输入栏

static AWECommentContainerViewController *DKFindActiveCommentController(UIViewController *controller, UIWindow *window) {
    if (!controller) return nil;

    if ([controller isKindOfClass:%c(AWECommentContainerViewController)]
        && [objc_getAssociatedObject(controller, &kCommentVisibleKey) boolValue]
        && controller.isViewLoaded
        && controller.view.window == window
        && DKCommentControllerIsStandard((AWECommentContainerViewController *)controller)) {
        return (AWECommentContainerViewController *)controller;
    }

    UIViewController *presentedMatch = DKFindActiveCommentController(controller.presentedViewController, window);
    if (presentedMatch) return (AWECommentContainerViewController *)presentedMatch;
    for (UIViewController *child in controller.childViewControllers) {
        AWECommentContainerViewController *match = DKFindActiveCommentController(child, window);
        if (match) return match;
    }
    return nil;
}

static AWECommentContainerViewController *DKActiveCommentControllerInWindow(UIWindow *window) {
    if (!window) return nil;
    return DKFindActiveCommentController(window.rootViewController, window);
}

// 作品详情页底栏移除开关开启，或评论输入栏处于隐藏/移除态时抑制该底栏。
static BOOL DKShouldSuppressDetailInputBackground(AWECommentInputBackgroundView *backgroundView) {
    if (DKPrefBool(DKKeyDetailHideBottomBar)) return YES;
    AWECommentContainerViewController *controller = DKActiveCommentControllerInWindow(backgroundView.window);
    return DKCommentControllerShouldFill(controller);
}

// 协调器垫在底栏下方的整块底色只在配置底色与滚动时跟随底栏 alpha；
// 改写底栏 alpha 后按同一规则同步，首帧即与底栏一致。
static void DKSyncDetailBarFillAlpha(AWECommentInputBackgroundView *backgroundView) {
    if (!gDetailBarFillAvailable) return;
    UIResponder *responder = backgroundView.nextResponder;
    for (NSUInteger i = 0; responder && i < kDKDetailControllerResponderLimit; i++) {
        if ([responder isKindOfClass:%c(AWEAwemeDetailTableViewController)]) {
            AWEAwemeDetailBottomBarCoordinator *coordinator =
                [(AWEAwemeDetailTableViewController *)responder bottomBarCoordinator];
            if ([coordinator.activeBottomBarController bottomBarView] != backgroundView) return;
            UIView *fill = [coordinator awe_basicFrameFillBackgroundView];
            if (fill && fill.alpha != backgroundView.alpha) fill.alpha = backgroundView.alpha;
            return;
        }
        responder = responder.nextResponder;
    }
}

static void DKApplyDetailInputBackgroundState(AWECommentInputBackgroundView *backgroundView) {
    if (!backgroundView) return;
    if (DKShouldSuppressDetailInputBackground(backgroundView)) {
        DKSuppressView(backgroundView, NO);
    } else if ([objc_getAssociatedObject(backgroundView, &kViewManagedKey) boolValue]) {
        DKRestoreView(backgroundView);
    } else {
        return;
    }
    DKSyncDetailBarFillAlpha(backgroundView);
}

// 评论面板关闭时已离开窗口，直接遍历全部登记底栏按各自 window 重新判定。
static void DKRefreshDetailInputBackgrounds(void) {
    for (AWECommentInputBackgroundView *backgroundView in gDetailInputBackgroundViews.allObjects) {
        DKApplyDetailInputBackgroundState(backgroundView);
    }
}

#pragma mark - 评论控制器状态

static void DKApplyCommentControllerState(AWECommentContainerViewController *controller) {
    if (!controller || !controller.isViewLoaded) return;

    BOOL standard = DKCommentControllerIsStandard(controller);
    DKDisplayMode mode = DKCommentBarMode();
    BOOL suppress = DKCommentControllerShouldSuppress(controller);
    if (mode == DKDisplayModeShow || !standard) {
        objc_setAssociatedObject(controller, &kCommentEditingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIView *inputView = DKCommentInputContainer(controller);
    if (suppress) {
        DKSuppressView(inputView, NO);
    } else {
        DKRestoreView(inputView);
    }
    DKAdjustFade(inputView, DKCommentControllerShouldFade(controller) ? 0.0 : 1.0, CGSizeZero);
    DKCommentGlassRefreshInputCoverage(inputView);

    DKRefreshCommentListsInView(controller.view, mode == DKDisplayModeShow || !standard);
    DKApplyCommentEdgeEffectState(controller, DKCommentControllerShouldFill(controller));
    DKRefreshDetailInputBackgrounds();
}

static void DKRestoreCommentControllerState(AWECommentContainerViewController *controller) {
    if (!controller || !controller.isViewLoaded) return;

    UIView *inputView = DKCommentInputContainer(controller);
    DKRestoreView(inputView);
    DKAdjustFade(inputView, 1.0, CGSizeZero);
    DKCommentGlassRefreshInputCoverage(inputView);
    DKRefreshCommentListsInView(controller.view, YES);
    DKApplyCommentEdgeEffectState(controller, NO);
}

static AWECommentContainerViewController *DKCommentControllerForTextView(UIView *textView) {
    AWECommentContainerViewController *controller = DKCommentControllerForView(textView);
    UIView *inputView = DKCommentInputContainer(controller);
    if (!controller || !inputView || !DKViewIsDescendantOfView(textView, inputView)) return nil;
    return controller;
}

static void DKSetCommentEditing(AWECommentContainerViewController *controller, BOOL editing) {
    if (!controller || DKCommentBarMode() == DKDisplayModeShow || !DKCommentControllerIsStandard(controller)) return;

    objc_setAssociatedObject(controller, &kCommentEditingKey, @(editing), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKApplyCommentControllerState(controller);
}

%hook AWECommentContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, &kCommentVisibleKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKApplyCommentControllerState(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKApplyCommentControllerState(self);
}

// 半屏切全屏会重挂同一控制器并触发 viewDidDisappear:，仅在 view 真正离开 window 时收尾恢复。
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (self.viewIfLoaded.window) return;

    objc_setAssociatedObject(self, &kCommentVisibleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &kCommentEditingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKRestoreCommentControllerState(self);
    DKRefreshDetailInputBackgrounds();
}

%end

%hook AWEListKitMagicCollectionView

// 在 setFrame: 写入前直接修正传入高度，避免布局反馈环。
- (void)setFrame:(CGRect)frame {
    DKStretchCommentListFrame(self, &frame);
    %orig(frame);
}

- (void)setContentInset:(UIEdgeInsets)contentInset {
    if ([objc_getAssociatedObject(self, &kListApplyingContentInsetKey) boolValue]) {
        %orig(contentInset);
        return;
    }

    AWECommentContainerViewController *controller = DKCommentControllerForView(self);
    if (controller) {
        objc_setAssociatedObject(self, &kListNativeContentInsetKey,
                                 [NSValue valueWithUIEdgeInsets:contentInset],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (DKCommentControllerShouldFill(controller)) contentInset.bottom = 0.0;
    }
    %orig(contentInset);
}

- (void)setScrollIndicatorInsets:(UIEdgeInsets)scrollIndicatorInsets {
    if ([objc_getAssociatedObject(self, &kListApplyingIndicatorInsetKey) boolValue]) {
        %orig(scrollIndicatorInsets);
        return;
    }

    AWECommentContainerViewController *controller = DKCommentControllerForView(self);
    if (controller) {
        objc_setAssociatedObject(self, &kListNativeIndicatorInsetKey,
                                 [NSValue valueWithUIEdgeInsets:scrollIndicatorInsets],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (DKCommentControllerShouldFill(controller)) scrollIndicatorInsets.bottom = 0.0;
    }
    %orig(scrollIndicatorInsets);
}

- (void)layoutSubviews {
    %orig;
    AWECommentContainerViewController *controller = DKCommentControllerForView(self);
    BOOL forgetState = controller && (DKCommentBarMode() == DKDisplayModeShow || !DKCommentControllerIsStandard(controller));
    DKApplyCommentListState(self, forgetState);
}

%end

// 表情面板挂载/移除时立即重算底栏状态；非评论场景取不到评论控制器自动忽略。
%hook AWEIMEmoticonPanelContainerView

- (void)didMoveToWindow {
    %orig;
    DKApplyCommentControllerState(DKCommentControllerForView(self));
}

%end

%hook AWECommentInputBackgroundView

- (void)didMoveToWindow {
    %orig;
    if (self.window) [gDetailInputBackgroundViews addObject:self];
    DKApplyDetailInputBackgroundState(self);
}

- (void)layoutSubviews {
    %orig;
    DKApplyDetailInputBackgroundState(self);
}

%end

// 协调器的基础淡入在翻页后与按作品更新时把底栏和整块底色的 alpha 直接写回 1，不经底栏布局；
// 已抑制的底栏不参与淡入，协调器改走非淡入路径，整块底色仍按底栏 alpha 同步。
%group DKDetailBarBasicFadeHook

%hook AWEAwemeDetailBottomBarCoordinator

- (BOOL)awe_shouldApplyBasicFadeForController:(NSObject<AWEAwemeDetailBottomBarController> *)controller {
    UIView *bottomBarView = [controller bottomBarView];
    if (bottomBarView && [objc_getAssociatedObject(bottomBarView, &kViewSuppressedKey) boolValue]) return NO;
    return %orig;
}

%end

%end

#pragma mark - 设置与编辑状态

%ctor {
    gDetailInputBackgroundViews = [NSHashTable weakObjectsHashTable];
    gDetailBarFillAvailable =
        class_getInstanceMethod(NSClassFromString(@"AWEAwemeDetailTableViewController"), @selector(bottomBarCoordinator))
        && class_getInstanceMethod(NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator"),
                                   @selector(awe_basicFrameFillBackgroundView));

    %init;
    if (class_getInstanceMethod(NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator"),
                                @selector(awe_shouldApplyBasicFadeForController:))) {
        %init(DKDetailBarBasicFadeHook);
    }

    DKSettingsRegister(DKKeyCommentReplyBottomBarMode, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyCommentReplyBottomBarMode, @"评论区回复底栏", @[ @"显示", @"隐藏", @"移除" ]);
        return DKSettingsWithInfo(item, @"隐藏和移除均让评论列表铺满底部。隐藏时原输入栏位置仍可点击回复；移除时点击该区域由评论列表处理。回复编辑期间恢复原生输入界面。");
    });

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    gTextViewBeginEditingObserver = [center addObserverForName:UITextViewTextDidBeginEditingNotification
                                                       object:nil
                                                        queue:[NSOperationQueue mainQueue]
                                                   usingBlock:^(NSNotification *notification) {
        if (![notification.object isKindOfClass:[UIView class]]) return;
        UIView *textView = (UIView *)notification.object;
        AWECommentContainerViewController *controller = DKCommentControllerForTextView(textView);
        if (!controller) return;

        gEditingTextView = textView;
        gEditingController = controller;
        DKSetCommentEditing(controller, YES);
    }];
    gTextViewEndEditingObserver = [center addObserverForName:UITextViewTextDidEndEditingNotification
                                                     object:nil
                                                      queue:[NSOperationQueue mainQueue]
                                                 usingBlock:^(NSNotification *notification) {
        if (notification.object != gEditingTextView) return;

        __weak AWECommentContainerViewController *weakController = gEditingController;
        gEditingTextView = nil;
        gEditingController = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            // 期间又开始了新一轮编辑（如在回复框之间切换）就不再退出编辑态。
            if (gEditingTextView) return;
            DKSetCommentEditing(weakController, NO);
        });
    }];
}
