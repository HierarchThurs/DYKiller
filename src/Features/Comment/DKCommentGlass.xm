// DKCommentGlass.xm — 评论面板与输入区的液态玻璃材质替换，主面板与输入区玻璃上下拼接让位。

#import "DouyinHeaders.h"
#import "DKCommentGlass.h"
#import "DKCommentPadBackdrop.h"
#import "DKGlassFlexView.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>

static NSString *const kDKInnerControllerClass =
    @"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController";
static NSString *const kDKInputContainerClass =
    @"AWECommentInputViewSwiftImpl.CommentInputContainerView";
static NSString *const kDKFoldDisplayClass =
    @"AWECommentPanelListSwiftImpl.CommentFoldDisplayView";

static const CGFloat kDKSlotSizeTolerance = 0.5;
// 槽位无圆角时的顶部半径下限，避免有效圆角为 0 失去折射高光。
static const CGFloat kDKTopRadiusFloor = 8.0;
static const NSTimeInterval kDKGlassAnimationDuration = 0.25;
// 满幅底色清扫深度上限：主面板需覆盖至 Cell 内，输入栏容器仅到表情面板 tab 条。
static const NSUInteger kDKPanelCoverWalkDepth = 14;
static const NSUInteger kDKInputCoverWalkDepth = 8;
static const CGFloat kDKCoverMinHeight = 8.0;

#pragma mark - 状态（全部挂在被改动的视图上，多个评论面板并存也互不干扰）

static char kSlotOriginalColorKey;     // 槽位：抖音写的底色
static char kSlotGlassKey;             // 槽位：我们插的玻璃层
static char kCoverOriginalColorKey;    // 遮盖层：抖音写的底色
static char kGlassClearModeKey;         // 玻璃：当前 effect 是否按 Clear 构造
static char kGlassMaterializingKey;     // 玻璃：已排入 materialize，防止重复排队
static char kFoldMaskedHiddenKey;       // 被折叠条盖住的兄弟：抖音原本的 hidden

// 会话内是否接管过槽位，用于未开启时跳过查找与还原。
static BOOL gEverAttached = NO;
static NSHashTable *gGlassCarriers = nil;
static NSHashTable *gClearedCovers = nil;
static NSHashTable *gFoldMaskedViews = nil;
static __weak UIWindowScene *gObservedScene = nil;
static NSUInteger gRenderOptimizeBlocks = 0;
static __weak UIView *gLastPanelSlot = nil;
static __weak UIView *gLastFieldSlot = nil;
// 最近接管的输入栏容器，用作主面板让位与小表情栏清色的覆盖基准。
static __weak UIView *gLastInputContainer = nil;
// 在场的输入区附件栏（小表情栏 / 发布引导栏），同步时按输入区玻璃覆盖范围清底色。
static NSHashTable<UIView *> *gEmoticonBars = nil;
// 最近同步的评论控制器，供附件栏路径触发补同步。
static __weak UIViewController *gLastController = nil;

UIView *DKCommentGlassCurrentSlot(void) {
    return gLastPanelSlot;
}

UIView *DKCommentGlassCurrentField(void) {
    return gLastFieldSlot;
}

UIView *DKCommentGlassCurrentInputContainer(void) {
    return gLastInputContainer;
}

NSArray<UIView *> *DKCommentGlassCurrentEmoticonBars(void) {
    return gEmoticonBars.allObjects ?: @[];
}

NSUInteger DKCommentGlassRenderOptimizeBlocks(void) {
    return gRenderOptimizeBlocks;
}

#pragma mark - 小工具

static BOOL DKColorIsOpaque(UIColor *color) {
    return color && CGColorGetAlpha(color.CGColor) >= 0.99;
}

static BOOL DKViewIsVisible(UIView *view) {
    return view && !view.hidden && view.alpha >= 0.01;
}

// 输入栏隐藏使用透明 mask 保留点击；其后代玻璃也不再提供可见覆盖。
static BOOL DKViewChainVisible(UIView *view) {
    for (UIView *node = view; node; node = node.superview) {
        if (!DKViewIsVisible(node) || DKAdjustFadeFactor(node) < 0.01) return NO;
    }
    return YES;
}

#pragma mark - 材质与外观

// 抖音的 window override 恒为浅色，真实系统外观从 UIWindowScene 取。
static UIUserInterfaceStyle gGlassStyle = UIUserInterfaceStyleUnspecified;

static BOOL DKColorsEqual(UIColor *lhs, UIColor *rhs) {
    return lhs == rhs || [lhs isEqual:rhs];
}

static UIUserInterfaceStyle DKGlassStyleForView(UIView *view) {
    UIUserInterfaceStyle style = view.window.windowScene.traitCollection.userInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = gGlassStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = view.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleUnspecified ? UIUserInterfaceStyleLight : style;
}

static BOOL DKCommentGlassEnabled(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyCommentGlass);
}

static BOOL DKCommentGlassUsesClearMaterial(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyCommentGlassClear);
}

static UIUserInterfaceStyle DKGlassOverrideStyle(BOOL clear, UIUserInterfaceStyle style) {
    return clear ? UIUserInterfaceStyleUnspecified : style;
}

static UIColor *DKCommentGlassTint(BOOL clear, UIUserInterfaceStyle style) {
    return clear ? DKGlassTintForStyle(style) : nil;
}

static UIGlassEffect *DKMakeCommentGlassEffect(BOOL clear, UIUserInterfaceStyle style)
    API_AVAILABLE(ios(26.0)) {
    UIGlassEffect *effect = [UIGlassEffect effectWithStyle:
        clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    effect.tintColor = DKCommentGlassTint(clear, style);
    effect.interactive = YES;
    return effect;
}

static void DKRunGlassAnimation(UIViewController *controller, BOOL animated, void (^changes)(void)) {
    if (!changes) return;
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        [UIView performWithoutAnimation:changes];
        return;
    }

    id<UIViewControllerTransitionCoordinator> coordinator = controller.transitionCoordinator;
    if (coordinator && coordinator.isAnimated) {
        BOOL accepted = [coordinator
            animateAlongsideTransition:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
                changes();
            }
            completion:nil];
        if (accepted) return;
    }

    [UIView animateWithDuration:kDKGlassAnimationDuration
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                              | UIViewAnimationOptionAllowUserInteraction
                              | UIViewAnimationOptionCurveEaseInOut
                     animations:changes
                     completion:nil];
}

static void DKInstallGlassEffect(UIVisualEffectView *glass, UIGlassEffect *effect, BOOL clear)
    API_AVAILABLE(ios(26.0)) {
    glass.effect = effect;
    objc_setAssociatedObject(glass, &kGlassClearModeKey, @(clear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 仅当 Regular/Clear 档位、tint 或 interactive 变化时重建 effect；深浅外观通过 overrideUserInterfaceStyle 更新。
static BOOL DKGlassNeedsAppearance(UIVisualEffectView *glass, BOOL clear, UIUserInterfaceStyle style)
    API_AVAILABLE(ios(26.0)) {
    UIGlassEffect *current = [glass.effect isKindOfClass:UIGlassEffect.class]
        ? (UIGlassEffect *)glass.effect : nil;
    if (!current) return glass.effect != nil;

    NSNumber *installedClear = objc_getAssociatedObject(glass, &kGlassClearModeKey);
    if (!installedClear || installedClear.boolValue != clear) return YES;
    if (!current.interactive) return YES;
    return !DKColorsEqual(current.tintColor, DKCommentGlassTint(clear, style));
}

static void DKApplyGlassStyle(UIUserInterfaceStyle style, BOOL animated) API_AVAILABLE(ios(26.0)) {
    if (style == UIUserInterfaceStyleUnspecified) return;
    gGlassStyle = style;

    BOOL clear = DKCommentGlassUsesClearMaterial();
    NSArray<UIVisualEffectView *> *carriers = gGlassCarriers.allObjects;
    UIUserInterfaceStyle override = DKGlassOverrideStyle(clear, style);

    NSMutableArray<UIVisualEffectView *> *restyle = [NSMutableArray array];
    for (UIVisualEffectView *glass in carriers) {
        if (glass.overrideUserInterfaceStyle != override) {
            glass.overrideUserInterfaceStyle = override;
        }
        if (glass.effect && DKGlassNeedsAppearance(glass, clear, style)) [restyle addObject:glass];
    }
    if (restyle.count == 0) return;

    DKRunGlassAnimation(nil, animated, ^{
        for (UIVisualEffectView *glass in restyle) {
            DKInstallGlassEffect(glass, DKMakeCommentGlassEffect(clear, style), clear);
        }
    });
}

// 挂在场景上监听深浅色：系统一切换就重配，否则只能等抖音下一次布局才更新。
static void DKObserveGlassStyle(UIView *host) API_AVAILABLE(ios(26.0)) {
    UIWindowScene *scene = host.window.windowScene;
    if (!scene || scene == gObservedScene) return;
    gObservedScene = scene;
    [scene registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ]
                       withHandler:^(UIWindowScene *changed, __unused UITraitCollection *previous) {
        DKApplyGlassStyle(changed.traitCollection.userInterfaceStyle, YES);
    }];
}

#pragma mark - 槽位

// 槽位候选：当前带不透明底色，或底色已被我们清掉但记忆还在。
static BOOL DKIsSlotCandidate(UIView *view) {
    return objc_getAssociatedObject(view, &kSlotOriginalColorKey) != nil
        || DKColorIsOpaque(view.backgroundColor);
}

// 跳过 UIVisualEffectView 子树，避免扫入玻璃内部视图或其他插件的 effect 层。
static void DKCollectSlotCandidates(UIView *view, NSUInteger depth, NSMutableArray<UIView *> *candidates) {
    if (depth > 4) return;
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:UIVisualEffectView.class]) continue;
        if (DKIsSlotCandidate(subview)) [candidates addObject:subview];
        DKCollectSlotCandidates(subview, depth + 1, candidates);
    }
}

static UIView *DKPanelSlot(UIViewController *controller) {
    UIViewController *inner = DKChildControllerNamed(controller, kDKInnerControllerClass);
    return inner.isViewLoaded ? inner.view : nil;
}

static UIView *DKInputContainer(UIViewController *controller) {
    Class containerClass = NSClassFromString(kDKInputContainerClass);
    if (!containerClass || !controller.isViewLoaded) return nil;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:containerClass]) return subview;
    }
    return nil;
}

// 仅解析输入框圆角胶囊槽位；输入区整体底色由容器玻璃统一覆盖。
static UIView *DKInputFieldSlot(UIView *container) {
    if (!container) return nil;

    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    DKCollectSlotCandidates(container, 0, candidates);

    CGSize size = container.bounds.size;
    for (UIView *candidate in candidates) {
        // 跳过满宽底色槽与子面板，仅匹配非满宽胶囊。
        CGSize candidateSize = candidate.bounds.size;
        if (fabs(candidateSize.width - size.width) <= kDKSlotSizeTolerance) continue;
        // 排除圆角控件（如发送键），输入框胶囊本身不是 UIControl。
        if ([candidate isKindOfClass:UIControl.class]) continue;
        if (candidate.layer.cornerRadius > 0.0) return candidate;
    }
    return nil;
}

#pragma mark - 玻璃层

static void DKEnsureBackmost(UIView *slot, UIView *glass) {
    if (slot.subviews.firstObject == glass) return;
    [slot insertSubview:glass atIndex:0];
}

typedef NS_ENUM(NSUInteger, DKGlassShape) {
    // 上圆下方（主面板），顶部半径跟随槽位 cornerRadius。
    DKGlassShapeTopRounded = 0,
    // 输入框圆角，跟随槽位 cornerRadius。
    DKGlassShapeField,
    // 输入栏容器平角，与主面板上下拼接避免两角漏出视频。
    DKGlassShapeBarFlat,
    // 输入栏容器顶边超出主面板时改用上圆角。
    DKGlassShapeBarRounded,
};

static BOOL DKGlassShapeIsBar(DKGlassShape shape) {
    return shape == DKGlassShapeBarFlat || shape == DKGlassShapeBarRounded;
}

static void DKSyncPanelGlassHeight(void);
static void DKClearCoverLayers(UIView *slot, NSUInteger maxDepth);

// 输入栏容器尺寸变化时同步重算主面板让位高度（不改自身 frame），并补扫新出现的满幅底色。
@interface DKCommentBarGlassView : DKGlassFlexView {
    CGSize _dkSweptSize;   // 上次补扫时的容器尺寸，只在形态真的变了时再扫
}
@end

@implementation DKCommentBarGlassView

- (void)layoutSubviews {
    [super layoutSubviews];
    DKSyncPanelGlassHeight();

    // 尺寸变化代表输入区形态切换（展开/收起艾特或表情面板），补扫容器内满幅不透明底色。
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, _dkSweptSize)) return;
    _dkSweptSize = size;
    DKClearCoverLayers(self.superview, kDKInputCoverWalkDepth);
}

@end

// 以 nil effect 挂载，几何就位后再 materialize；禁止用 alpha 淡入：alpha < 1 会让玻璃失真甚至不显示。
static UIVisualEffectView *DKMakeGlassShell(DKGlassShape shape) API_AVAILABLE(ios(26.0)) {
    Class shellClass = DKGlassShapeIsBar(shape) ? DKCommentBarGlassView.class : DKGlassFlexView.class;
    DKGlassFlexView *glass = [[shellClass alloc] initWithEffect:nil];
    glass.userInteractionEnabled = NO;
    glass.alpha = 1.0;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    return glass;
}

// 圆角必须写在玻璃自身的 cornerConfiguration 上：宿主 masksToBounds 只会硬裁，玻璃得不到折射与高光。
static void DKApplyGlassShape(UIVisualEffectView *glass, UIView *slot, DKGlassShape shape)
    API_AVAILABLE(ios(26.0)) {
    // BarFlat 与 BarRounded 间切换必须显式写回 0 半径，不能留着上一次的圆角。
    if (shape == DKGlassShapeBarFlat) {
        glass.cornerConfiguration =
            [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:0.0]];
        return;
    }
    // 输入框跟随槽位 cornerRadius 而非写死 capsule，避免多行/加图拉高后两端过圆切出兄弟文字与缩略图。
    if (shape == DKGlassShapeField) {
        CGFloat radius = slot.layer.cornerRadius;
        glass.cornerConfiguration = radius > 0.0
            ? [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radius]]
            : [UICornerConfiguration capsuleConfiguration];
        return;
    }

    CGFloat floor = slot.layer.cornerRadius;
    if (floor <= 0.0) floor = kDKTopRadiusFloor;
    UICornerRadius *top = [UICornerRadius containerConcentricRadiusWithMinimum:floor];
    glass.cornerConfiguration =
        [UICornerConfiguration configurationWithUniformTopRadius:top
                                                bottomLeftRadius:nil
                                               bottomRightRadius:nil];
}

static void DKMaterializeGlass(UIVisualEffectView *glass, UIViewController *controller)
    API_AVAILABLE(ios(26.0)) {
    if (!glass || glass.effect || [objc_getAssociatedObject(glass, &kGlassMaterializingKey) boolValue]) return;
    objc_setAssociatedObject(glass, &kGlassMaterializingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DKRunGlassAnimation(controller, YES, ^{
        if (!glass.superview || !DKCommentGlassEnabled()) {
            objc_setAssociatedObject(glass, &kGlassMaterializingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }

        UIUserInterfaceStyle style = gGlassStyle;
        if (style == UIUserInterfaceStyleUnspecified) style = DKGlassStyleForView(glass);
        BOOL clear = DKCommentGlassUsesClearMaterial();
        glass.overrideUserInterfaceStyle = DKGlassOverrideStyle(clear, style);
        DKInstallGlassEffect(glass, DKMakeCommentGlassEffect(clear, style), clear);
        objc_setAssociatedObject(glass, &kGlassMaterializingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // effect 写入晚于布局，materialize 后补算主面板让位高度，避免双层玻璃重叠。
        DKSyncPanelGlassHeight();
    });
}

static BOOL DKClearSlotColor(UIView *slot) {
    if (objc_getAssociatedObject(slot, &kSlotOriginalColorKey)) {
        if (DKColorIsOpaque(slot.backgroundColor)) slot.backgroundColor = UIColor.clearColor;
        return YES;
    }
    UIColor *current = slot.backgroundColor;
    if (!DKColorIsOpaque(current)) return NO;
    objc_setAssociatedObject(slot, &kSlotOriginalColorKey, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    slot.backgroundColor = UIColor.clearColor;
    gEverAttached = YES;
    return YES;
}

// 折叠提示条视图类；Swift 实现的类名带点，首次取用时缓存。
static Class DKFoldDisplayClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(kDKFoldDisplayClass); });
    return cls;
}

static BOOL DKIsCoverCandidate(UIView *view, UIView *slot) {
    if (!view || view == slot) return NO;
    if (view.hidden || view.alpha < 0.01) return NO;
    if ([view isKindOfClass:UILabel.class]
        || [view isKindOfClass:UIControl.class]
        || [view isKindOfClass:UIImageView.class]) {
        return NO;
    }
    if (!DKColorIsOpaque(view.backgroundColor)) return NO;
    if (fabs(CGRectGetWidth(view.bounds) - CGRectGetWidth(slot.bounds)) > 1.0) return NO;
    return CGRectGetHeight(view.bounds) >= kDKCoverMinHeight;
}

static void DKClearCoverColor(UIView *view) {
    if (objc_getAssociatedObject(view, &kCoverOriginalColorKey)) {
        if (DKColorIsOpaque(view.backgroundColor)) view.backgroundColor = UIColor.clearColor;
        return;
    }
    if (!DKColorIsOpaque(view.backgroundColor)) return;
    objc_setAssociatedObject(view, &kCoverOriginalColorKey,
                             view.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gClearedCovers addObject:view];
    view.backgroundColor = UIColor.clearColor;
}

// 清扫满幅不透明容器底色（如列表底边垫底块、输入区子面板底色），跳过文字、控件与图片视图。
static void DKWalkClearCovers(UIView *view, UIView *slot, NSUInteger depth, NSUInteger maxDepth) {
    if (depth > maxDepth) return;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UIVisualEffectView.class]) continue;
        if (DKIsCoverCandidate(sub, slot)) DKClearCoverColor(sub);
        if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
        DKWalkClearCovers(sub, slot, depth + 1, maxDepth);
    }
}

static void DKClearCoverLayers(UIView *slot, NSUInteger maxDepth) {
    if (!slot) return;
    DKWalkClearCovers(slot, slot, 0, maxDepth);
}

static void DKRestoreCoverColor(UIView *view) {
    UIColor *original = objc_getAssociatedObject(view, &kCoverOriginalColorKey);
    if (!original) return;
    objc_setAssociatedObject(view, &kCoverOriginalColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.backgroundColor = original;
}

static void DKRestoreAllCovers(void) {
    NSArray<UIView *> *views = gClearedCovers.allObjects;
    [gClearedCovers removeAllObjects];
    for (UIView *view in views) DKRestoreCoverColor(view);
}

// 槽位已有其他 UIVisualEffectView 时退让；该判定只在尚未接管时生效，接管之后层级由 DKEnsureBackmost 维持。
// requireOpaque 为 YES 时只有本来就带不透明底色的槽位才接管（输入框胶囊必须原有底色）；
// 主面板槽位按类名认定，原生底色透明也要挂。
static UIView *DKAttachGlass(UIView *slot, DKGlassShape shape, BOOL requireOpaque)
    API_AVAILABLE(ios(26.0)) {
    UIView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    if (!glass && [slot.subviews.firstObject isKindOfClass:UIVisualEffectView.class]) return nil;

    BOOL cleared = DKClearSlotColor(slot);
    if (requireOpaque && !cleared) return nil;

    if (!glass) {
        glass = DKMakeGlassShell(shape);
        objc_setAssociatedObject(slot, &kSlotGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gGlassCarriers addObject:glass];
        gEverAttached = YES;
    }

    ((DKGlassFlexView *)glass).flexSourceView = slot;
    DKApplyGlassShape((UIVisualEffectView *)glass, slot, shape);
    return glass;
}

static void DKDetachGlass(UIView *slot) {
    UIView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    UIColor *original = objc_getAssociatedObject(slot, &kSlotOriginalColorKey);
    if (!glass && !original) return;

    [glass removeFromSuperview];
    if (original) slot.backgroundColor = original;

    objc_setAssociatedObject(slot, &kSlotOriginalColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slot, &kSlotGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - 让位

// 仅当输入栏玻璃已完成 materialize 且可见链有效时，才计入覆盖。
static UIVisualEffectView *DKUsableInputGlass(void) {
    UIVisualEffectView *glass = objc_getAssociatedObject(gLastInputContainer, &kSlotGlassKey);
    if (!glass || !glass.effect || !glass.window || !DKViewChainVisible(glass)) return nil;
    return glass;
}

// 校验输入栏玻璃同窗口、同控制器、满宽且贴底，成立时输出其顶边在槽位内的 y（可为负）。
static BOOL DKInputGlassCoverage(UIView *slot, CGFloat *coverTop) {
    UIVisualEffectView *glass = DKUsableInputGlass();
    if (!glass || !slot.window || glass.window != slot.window) return NO;
    if (!slot.superview || ![gLastInputContainer isDescendantOfView:slot.superview]) return NO;

    CGRect cover = [glass convertRect:glass.bounds toView:slot];
    CGSize size = slot.bounds.size;
    if (CGRectGetMinX(cover) > 0.5 || CGRectGetMaxX(cover) < size.width - 0.5) return NO;
    if (CGRectGetMaxY(cover) < size.height - 0.5) return NO;

    *coverTop = CGRectGetMinY(cover);
    return YES;
}

// 主面板玻璃截断到输入栏玻璃顶边以避免双层叠加，判据不成立时回退满幅。
// DKCommentGlassSync 内禁用隐式动画；由输入栏 layoutSubviews 触发时继承键盘动画上下文。
static void DKSyncPanelGlassHeight(void) {
    UIView *slot = gLastPanelSlot;
    UIVisualEffectView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    if (!glass || !DKCommentGlassEnabled()) return;

    CGFloat coverTop = 0.0;
    BOOL covered = DKInputGlassCoverage(slot, &coverTop);
    // 整块被盖住时改用 hidden 而非高度置 0，避免零尺寸导致 UIGlassEffect 材质层失效。
    BOOL entirelyCovered = covered && coverTop <= 0.5;
    if (glass.hidden != entirelyCovered) glass.hidden = entirelyCovered;
    if (entirelyCovered) return;

    CGRect target = slot.bounds;
    if (covered) target.size.height = coverTop;
    if (!CGRectEqualToRect(glass.frame, target)) glass.frame = target;
}

void DKCommentGlassRefreshInputCoverage(UIView *container) {
    if (container && container == gLastInputContainer) DKSyncPanelGlassHeight();
}

#pragma mark - 折叠提示条

// 评论折叠提示条预置于 Cell 内，折叠时靠不透明底色遮盖时间/回复 label；
// 清底色须同步隐藏被其完整包含的可见兄弟，取消折叠时按当前状态恢复。
static const NSUInteger kDKFoldWalkDepth = 3;

static BOOL DKFoldRowActive(UIView *fold) {
    if (!DKViewIsVisible(fold)) return NO;
    return DKColorIsOpaque(fold.backgroundColor)
        || objc_getAssociatedObject(fold, &kCoverOriginalColorKey) != nil;
}

static void DKUnmaskFoldSibling(UIView *view) {
    NSNumber *original = objc_getAssociatedObject(view, &kFoldMaskedHiddenKey);
    if (!original) return;
    objc_setAssociatedObject(view, &kFoldMaskedHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [gFoldMaskedViews removeObject:view];
    view.hidden = original.boolValue;
}

static void DKRestoreAllFoldMasks(void) {
    NSArray<UIView *> *views = gFoldMaskedViews.allObjects;
    for (UIView *view in views) DKUnmaskFoldSibling(view);
    [gFoldMaskedViews removeAllObjects];
}

// 仅隐藏被提示条 frame 完整包含的兄弟视图，避免误藏头像、正文与操作按钮。
static void DKSyncFoldRow(UIView *fold) {
    UIView *parent = fold.superview;
    if (!parent) return;

    if (!DKFoldRowActive(fold)) {
        // 取消折叠时只恢复兄弟视图，不写回提示条底色：alpha 动画期间 model 值已为 0，
        // 写回不透明色会在收起动画中闪白；关开关时由 DKRestoreAllCovers 统一还原。
        for (UIView *sibling in parent.subviews) DKUnmaskFoldSibling(sibling);
        return;
    }

    DKClearCoverColor(fold);
    CGRect covered = fold.frame;
    for (UIView *sibling in parent.subviews) {
        if (sibling == fold) continue;
        if (objc_getAssociatedObject(sibling, &kFoldMaskedHiddenKey)) continue;
        if (sibling.hidden || !CGRectContainsRect(covered, sibling.frame)) continue;
        objc_setAssociatedObject(sibling, &kFoldMaskedHiddenKey, @(sibling.hidden),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gFoldMaskedViews addObject:sibling];
        sibling.hidden = YES;
    }
}

static void DKSyncFoldRowsIn(UIView *view, Class foldClass, NSUInteger depth) {
    if (depth > kDKFoldWalkDepth) return;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:foldClass]) {
            DKSyncFoldRow(sub);
            continue;
        }
        if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
        DKSyncFoldRowsIn(sub, foldClass, depth + 1);
    }
}

#pragma mark - 输入区小控件栏

// 小表情栏与发布引导栏位于 UITextEffectsWindow，其窗口坐标落在输入栏玻璃内时仅清不透明底色，
// 透出下层输入栏玻璃；无法确认被输入栏玻璃覆盖时保持原生。
static void DKApplyEmoticonBars(void) {
    if (!DKCommentGlassEnabled()) return;
    UIVisualEffectView *glass = DKUsableInputGlass();
    if (!glass) return;

    // 两个窗口都是满屏同原点，各自的窗口坐标可以直接比。
    CGRect glassRect = [glass convertRect:glass.bounds toView:nil];
    for (UIView *bar in gEmoticonBars.allObjects) {
        if (!bar.window) continue;
        CGRect barRect = [bar convertRect:bar.bounds toView:nil];
        if (!CGRectContainsRect(CGRectInset(glassRect, -0.5, -0.5), barRect)) continue;
        DKClearCoverColor(bar);
    }
}

#pragma mark - 同步

// 输入区玻璃挂在容器上统一覆盖底色槽、艾特与表情面板，容器内不透明底由满幅清扫清除。
// 输入栏被 DKCommentBottomBar 置透明时跳过；输入框胶囊独立挂玻璃，不嵌套 UIGlassContainerEffect。
static void DKSyncInputGlass(UIView *container) API_AVAILABLE(ios(26.0)) {
    if (!DKViewIsVisible(container)) return;

    UIView *panel = gLastPanelSlot;
    BOOL freeTopEdge = panel.window == container.window
        && [container convertPoint:CGPointZero toView:panel].y < -0.5;
    DKGlassShape shape = freeTopEdge ? DKGlassShapeBarRounded : DKGlassShapeBarFlat;

    UIVisualEffectView *barGlass = (UIVisualEffectView *)DKAttachGlass(container, shape, NO);
    if (barGlass) {
        gLastInputContainer = container;
        ((DKGlassFlexView *)barGlass).flexSourceView = container;
        if (!CGRectEqualToRect(barGlass.frame, container.bounds)) {
            barGlass.frame = container.bounds;
        }
        DKEnsureBackmost(container, barGlass);
        DKClearCoverLayers(container, kDKInputCoverWalkDepth);
    }

    UIView *field = DKInputFieldSlot(container);
    if (!field) return;

    UIVisualEffectView *glass = (UIVisualEffectView *)DKAttachGlass(field, DKGlassShapeField, YES);
    if (!glass) return;
    gLastFieldSlot = field;
    if (!CGRectEqualToRect(glass.frame, field.bounds)) glass.frame = field.bounds;
    DKEnsureBackmost(field, glass);
}

static void DKMaterializeSlotGlass(UIView *slot, UIViewController *controller) API_AVAILABLE(ios(26.0)) {
    if (!slot) return;
    UIVisualEffectView *glass = objc_getAssociatedObject(slot, &kSlotGlassKey);
    if (glass) DKMaterializeGlass(glass, controller);
}

static void DKCommentGlassSync(UIViewController *controller) API_AVAILABLE(ios(26.0)) {
    BOOL enabled = DKCommentGlassEnabled();
    if (!enabled && !gEverAttached) return;

    UIView *panel = DKPanelSlot(controller);
    if (!panel) return;

    UIView *inputContainer = DKInputContainer(controller);

    if (!enabled) {
        DKDetachGlass(panel);
        DKDetachGlass(inputContainer);
        DKDetachGlass(DKInputFieldSlot(inputContainer));
        DKRestoreAllCovers();
        DKRestoreAllFoldMasks();
        return;
    }

    DKObserveGlassStyle(panel);
    UIUserInterfaceStyle style = DKGlassStyleForView(panel);

    // 禁用隐式动画同步几何，materialize 在事务外单独触发。
    UIVisualEffectView *panelGlass = nil;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    panelGlass = (UIVisualEffectView *)DKAttachGlass(panel, DKGlassShapeTopRounded, NO);
    if (panelGlass) {
        gLastPanelSlot = panel;
        gLastController = controller;

        DKEnsureBackmost(panel, panelGlass);
        DKClearCoverLayers(panel, kDKPanelCoverWalkDepth);

        // 先摆输入栏，再按它实际盖住的那一段给主面板玻璃定高。
        DKSyncInputGlass(inputContainer);
        DKSyncPanelGlassHeight();
    }

    [CATransaction commit];

    if (panelGlass) {
        DKApplyGlassStyle(style, YES);
        DKMaterializeGlass(panelGlass, controller);
        if (DKViewIsVisible(inputContainer)) {
            DKMaterializeSlotGlass(inputContainer, controller);
            DKMaterializeSlotGlass(DKInputFieldSlot(inputContainer), controller);
        }
        DKApplyEmoticonBars();
    }
}

#pragma mark - Hook

%group DKCommentGlassHooks

%hook AWECommentContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKCommentPadBackdropSync(self);
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DKCommentPadBackdropSync(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKCommentPadBackdropSync(self);
    if (@available(iOS 26.0, *)) DKCommentGlassSync(self);
}

%end

%hook UIView

- (void)setBackgroundColor:(UIColor *)color {
    if ((objc_getAssociatedObject(self, &kCoverOriginalColorKey)
         || objc_getAssociatedObject(self, &kSlotOriginalColorKey))
        && DKColorIsOpaque(color)) {
        %orig(UIColor.clearColor);
        return;
    }
    %orig;
}

%end

%end

// 键盘附件栏不在评论控制器视图树内，单独登记并在关闭还原时不重入同步。
// 只在功能开启时处理：关闭还原会把底色写回，引导栏的写入钩子不能在此再触发同步。
static void DKTrackEmoticonBar(UIView *bar) API_AVAILABLE(ios(26.0)) {
    if (!DKCommentGlassEnabled()) return;
    [gEmoticonBars addObject:bar];
    DKApplyEmoticonBars();
    // 常驻底栏被隐藏时回复态切出可能不触发容器布局，附件栏上屏且无输入栏玻璃时补同步一次。
    if (!DKUsableInputGlass() && gLastController) DKCommentGlassSync(gLastController);
}

%group DKCommentEmoticonHook

%hook AWECommentMiniEmoticonPanelView

- (void)layoutSubviews {
    %orig;
    if (@available(iOS 26.0, *)) DKTrackEmoticonBar(self);
}

%end

%end

// 发布引导栏在键盘弹出/收起时写入白底且晚于自身布局，在写入点登记并清底色。
%group DKCommentGuidanceHook

%hook AWECommentPublishGuidanceView

- (void)setBackgroundColor:(UIColor *)color {
    %orig;
    if (@available(iOS 26.0, *)) DKTrackEmoticonBar(self);
}

%end

%end

// 折叠会改变 Cell 高度并触发列表重排，在列表布局落定后幂等收敛折叠提示条。
%group DKCommentFoldHook

%hook AWEListKitMagicCollectionView

- (void)layoutSubviews {
    %orig;
    if (!DKCommentGlassEnabled()) return;
    Class foldClass = DKFoldDisplayClass();
    if (!foldClass) return;
    DKSyncFoldRowsIn(self, foldClass, 0);
}

%end

%end

// 艾特面板全部子视图底色均取自 obtainPanelColor，从取色口返回透明即可覆盖所有子形态。
%group DKCommentSearchPanelHook

%hook AWECommentSearchViewController

- (id)obtainPanelColor {
    // 懒加载首次取色时视图尚未挂载到输入容器，按输入区玻璃在屏而非视图层级判定。
    return DKCommentGlassEnabled() && DKUsableInputGlass() ? UIColor.clearColor : %orig;
}

%end

%end

// 关闭评论区不透明绘制优化实验，避免列表容器与文字视图被写入不透明底色遮挡玻璃。
%group DKCommentRenderOptimizeHook

%hook AWECommentABTestSettings

+ (BOOL)enableCommentRenderingOptimize:(id)context {
    if (DKCommentGlassEnabled()) {
        gRenderOptimizeBlocks++;
        return NO;
    }
    return %orig;
}

%end

%end

#pragma mark - 设置项注册

%ctor {
    gGlassCarriers = [NSHashTable weakObjectsHashTable];
    gClearedCovers = [NSHashTable weakObjectsHashTable];
    gFoldMaskedViews = [NSHashTable weakObjectsHashTable];
    gEmoticonBars = [NSHashTable weakObjectsHashTable];

    DKSettingsRegister(DKKeyCommentGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeGlassChoice(DKKeyCommentGlass, DKKeyCommentGlassClear, @"评论区液态玻璃", ^{
            void (^refresh)(void) = ^{
                DKCommentPadBackdropRefresh();
                UIView *slot = gLastPanelSlot;
                UIUserInterfaceStyle current = gGlassStyle;
                if (slot.window.windowScene) current = DKGlassStyleForView(slot);
                else if (current == UIUserInterfaceStyleUnspecified && slot) current = DKGlassStyleForView(slot);
                if (@available(iOS 26.0, *)) DKApplyGlassStyle(current, YES);
            };
            if ([NSThread isMainThread]) refresh();
            else dispatch_async(dispatch_get_main_queue(), refresh);
        });
        return DKSettingsWithInfo(item,
            @"评论面板与输入框的材质：关闭时保持抖音原生样式；模糊玻璃使用系统 Regular；清透玻璃显示更多背后视频细节。");
    });

    if (DKGlassOSAvailable()) {
        %init(DKCommentGlassHooks);

        if (NSClassFromString(@"AWECommentMiniEmoticonPanelView")) {
            %init(DKCommentEmoticonHook);
        }

        // 引导栏无自有 setBackgroundColor:，须在 DKCommentGlassHooks 后初始化以转调已挂钩的 UIView 实现。
        if (NSClassFromString(@"AWECommentPublishGuidanceView")) {
            %init(DKCommentGuidanceHook);
        }

        if (NSClassFromString(@"AWEListKitMagicCollectionView") && DKFoldDisplayClass()) {
            %init(DKCommentFoldHook);
        }

        Class searchPanel = NSClassFromString(@"AWECommentSearchViewController");
        if ([searchPanel instancesRespondToSelector:@selector(obtainPanelColor)]) {
            %init(DKCommentSearchPanelHook);
        }

        // 校验类与选择子存在再初始化，避免 internal generator 为缺失方法新增空转发实现。
        Class abTest = NSClassFromString(@"AWECommentABTestSettings");
        if ([abTest respondsToSelector:@selector(enableCommentRenderingOptimize:)]) {
            %init(DKCommentRenderOptimizeHook);
        }
    }
}
