// DKVideoPageChrome.xm — 视频页、图文页与直播预览的页面修饰：背景延伸、遮罩、压暗拉伸、缩放抑制与 HUD 抬升。

#import "DouyinHeaders.h"
#import "DKVideoFullscreen.h"
#import "DKVideoFeedTable.h"
#import "DKUtils.h"
#import <objc/runtime.h>
#import <math.h>

// 覆盖 @3x 像素对齐与亚像素漂移的容差。
static const CGFloat kDKSignatureTolerance = 0.5;

static Class DKMergeClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AWEDPlayerViewController_Merge");
    });
    return cls;
}

#pragma mark - 全屏目标判定

static AWEDPlayerViewController_Merge *DKMergeForView(UIView *view) {
    Class mergeCls = DKMergeClass();
    if (!mergeCls) return nil;

    UIResponder *responder = view.nextResponder;
    for (NSUInteger i = 0; responder && i < 40; i++) {
        if ([responder isKindOfClass:mergeCls]) {
            return (AWEDPlayerViewController_Merge *)responder;
        }
        responder = responder.nextResponder;
    }
    return nil;
}

// 仅容器目标高度超出父视图时拉伸底部渐变（已撑高视频表的页面原生即满高）。
static BOOL DKMergeIsStretchedTarget(AWEDPlayerViewController_Merge *merge) {
    if (!merge || !merge.isViewLoaded) return NO;

    UIView *view = merge.view;
    CGRect target = DKVideoContainerTargetFrame(view);
    if (CGRectIsNull(target) || !view.superview) return NO;
    return CGRectGetHeight(target)
        > CGRectGetHeight(view.superview.bounds) + kDKSignatureTolerance;
}

#pragma mark - 视频容器重钉

// willDisplay 补正先写 frame 后绑 model 的复用滞后；viewDidLayoutSubviews 补正入 Cell 前
// 被放行的写入。补正后 frame 与目标一致，下一轮不再写回，不成布局环。
static NSUInteger gPinWillDisplay = 0;
static NSUInteger gPinLayout = 0;

NSString *DKVideoContainerPinStats(void) {
    return [NSString stringWithFormat:@"willDisplay 重钉=%lu  布局后兜底=%lu",
            (unsigned long)gPinWillDisplay, (unsigned long)gPinLayout];
}

static BOOL DKPinMergeToTarget(UIViewController *merge) {
    UIView *view = merge.viewIfLoaded;
    if (!view) return NO;

    CGRect target = DKVideoContainerTargetFrame(view);
    if (CGRectIsNull(target) || DKRectsClose(view.frame, target)) return NO;

    view.frame = target;
    return YES;
}

%hook AWEDPlayerViewController_Merge

- (void)willDisplay {
    %orig;
    if (DKPinMergeToTarget(self)) gPinWillDisplay++;
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKPinMergeToTarget(self)) gPinLayout++;
}

// 视频全屏或评论冻结开启时拦截评论区缩窗。
- (void)videoDidShrink {
    if (!DKVideoFullscreenOn() && !DKCommentFreezeOn()) {
        %orig;
        return;
    }

    UIView *gradient = self.gradientBackgroundView;
    if (gradient && gradient.alpha < 1.0) {
        gradient.alpha = 1.0;
    }
}

%end

#pragma mark - 背景延伸至底栏

static char kDKBackdropAppliedKey;    // 挂内容控制器：是否接管过
static char kDKCellBackdropKey;       // 挂承载视图：原背景色

// 从内容根向上取首个高度超出其底边的祖先作为背景延伸承载层。
static UIView *DKBackdropCanvas(UIView *anchor) {
    UIView *contentView = DKCellContentView(anchor);
    if (!contentView) return nil;

    for (UIView *ancestor = anchor.superview; ancestor; ancestor = ancestor.superview) {
        CGRect rect = [anchor convertRect:anchor.bounds toView:ancestor];
        if (CGRectGetHeight(ancestor.bounds)
            > CGRectGetMaxY(rect) + kDKSignatureTolerance) {
            return ancestor;
        }
        if (ancestor == contentView) break;
    }
    return nil;
}

// 按关联标记沿祖先链回收背景色，不假设固定承载层。
static void DKRestoreBackdrop(UIView *anchor, UIView *except) {
    UIView *ancestor = anchor.superview;
    for (NSUInteger i = 0; ancestor && i < 12; i++, ancestor = ancestor.superview) {
        if (ancestor == except) continue;

        id baseline = objc_getAssociatedObject(ancestor, &kDKCellBackdropKey);
        if (!baseline) continue;

        ancestor.backgroundColor =
            baseline == [NSNull null] ? nil : (UIColor *)baseline;
        objc_setAssociatedObject(
            ancestor,
            &kDKCellBackdropKey,
            nil,
            OBJC_ASSOCIATION_RETAIN_NONATOMIC
        );
    }
}

// 将 playerBackgroundView 背景色延伸至下方外露祖先；color 为 nil 时还原。
static void DKSyncBackdrop(id owner, UIView *anchor, UIColor *color) {
    BOOL applied = objc_getAssociatedObject(owner, &kDKBackdropAppliedKey) != nil;
    if (!anchor || (!color && !applied)) return;

    UIView *canvas = (color && DKVideoFullscreenOn()) ? DKBackdropCanvas(anchor) : nil;

    DKRestoreBackdrop(anchor, canvas);
    if (!canvas) {
        objc_setAssociatedObject(owner, &kDKBackdropAppliedKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    if (!objc_getAssociatedObject(canvas, &kDKCellBackdropKey)) {
        objc_setAssociatedObject(canvas, &kDKCellBackdropKey,
                                 canvas.backgroundColor ?: (id)[NSNull null],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![canvas.backgroundColor isEqual:color]) {
        canvas.backgroundColor = color;
    }
    objc_setAssociatedObject(owner, &kDKBackdropAppliedKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 优先取显示容器持有的背景层，仅跟随已挂载且可见的背景。
static UIColor *DKPlayerBackdropColor(AWEPlayVideoViewController *controller) {
    UIView *backdrop = [controller respondsToSelector:@selector(getPlayerBackgroundView)]
        ? [controller getPlayerBackgroundView] : controller.playerBackgroundView;
    return (backdrop.superview && !backdrop.hidden) ? backdrop.backgroundColor : nil;
}

static Class DKRichContentContainerClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"RichContentContainerViewController");
    });
    return cls;
}

// 图文 cell 嵌套的隐藏播放器与图文共用祖先链，跳过以防覆写图文背景。
static BOOL DKIsUnderRichContent(UIViewController *controller) {
    Class richCls = DKRichContentContainerClass();
    if (!richCls) return NO;
    for (NSUInteger i = 0; controller && i < 12; i++) {
        if ([controller isKindOfClass:richCls]) return YES;
        controller = controller.parentViewController;
    }
    return NO;
}

static void DKSyncPlayerBackdrop(AWEPlayVideoViewController *controller) {
    if (DKIsUnderRichContent(controller)) return;
    DKSyncBackdrop(controller, controller.viewIfLoaded,
                   DKVideoFullscreenOn() ? DKPlayerBackdropColor(controller) : nil);
}

%hook AWEPlayVideoViewController

- (void)setPlayerBackgroundView:(UIView *)backgroundView {
    %orig;
    DKSyncPlayerBackdrop(self);
}

- (void)updatePlayerBackgroundViewIfNeededWhenLandscape:(BOOL)landscape fromHomepageHot:(BOOL)fromHomepageHot {
    %orig;
    DKSyncPlayerBackdrop(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKSyncPlayerBackdrop(self);
}

%end

#pragma mark - 图文

static NSHashTable<UIView *> *gDKManagedVisualViews;
static char kDKRichClipKey;
static char kDKKnowledgeTransformKey;
static char kDKRichGradientTransformKey;
static char kDKVideoGradientTransformKey;
static char kDKLiveChromeTransformKey;

// center/bounds/anchorPoint 不受 transform 影响，可据此还原应用 transform 前的几何。
static CGRect DKIdentityFrameInSuperview(UIView *view) {
    CGFloat width = CGRectGetWidth(view.bounds);
    CGFloat height = CGRectGetHeight(view.bounds);
    CGFloat minX = view.center.x - width * view.layer.anchorPoint.x;
    CGFloat minY = view.center.y - height * view.layer.anchorPoint.y;
    return CGRectMake(minX, minY, width, height);
}

// 仅接管单位矩阵 transform 的目标，首次接管保存原值以便还原。
static BOOL DKApplyVerticalStretch(
    UIView *view,
    const void *baselineKey,
    CGFloat top,
    CGFloat targetBottom
) {
    if (!view) return NO;

    CGFloat height = CGRectGetHeight(view.bounds);
    if (height <= 0.0 || targetBottom <= top + height + kDKSignatureTolerance) {
        return NO;
    }

    CGFloat scaleY = (targetBottom - top) / height;
    if (scaleY <= 1.0 + 1e-4) return NO;

    NSValue *baseline = objc_getAssociatedObject(view, baselineKey);
    if (!baseline) {
        if (!CGAffineTransformIsIdentity(view.transform)) return NO;
        baseline = [NSValue valueWithCGAffineTransform:view.transform];
        objc_setAssociatedObject(view, baselineKey, baseline,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGAffineTransform transform = CGAffineTransformMake(
        1.0, 0.0, 0.0, scaleY, 0.0, (height / 2.0) * (scaleY - 1.0));
    if (!CGAffineTransformEqualToTransform(view.transform, transform)) {
        view.transform = transform;
    }
    return YES;
}

// 纵向平移抬升（与拉伸同规则：不覆盖原生非单位 transform）。
static BOOL DKApplyVerticalLift(UIView *view, const void *baselineKey, CGFloat lift) {
    if (!view || lift <= kDKSignatureTolerance) return NO;

    NSValue *baseline = objc_getAssociatedObject(view, baselineKey);
    if (!baseline) {
        if (!CGAffineTransformIsIdentity(view.transform)) return NO;
        baseline = [NSValue valueWithCGAffineTransform:view.transform];
        objc_setAssociatedObject(view, baselineKey, baseline,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGAffineTransform transform = CGAffineTransformMakeTranslation(0.0, -lift);
    if (!CGAffineTransformEqualToTransform(view.transform, transform)) {
        view.transform = transform;
    }
    return YES;
}

static void DKRestoreTransformBaseline(UIView *view, const void *baselineKey) {
    NSValue *baseline = objc_getAssociatedObject(view, baselineKey);
    if (!baseline) return;

    view.transform = baseline.CGAffineTransformValue;
    objc_setAssociatedObject(view, baselineKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 仅解除阻挡图文溢出的裁剪层，未开启裁剪的不接管。
static void DKAllowRichOverflow(UIView *view) {
    if (!view) return;

    if (!objc_getAssociatedObject(view, &kDKRichClipKey)) {
        if (!view.clipsToBounds) return;
        objc_setAssociatedObject(view, &kDKRichClipKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDKManagedVisualViews addObject:view];
    }
    if (view.clipsToBounds) view.clipsToBounds = NO;
}

static void DKRestoreRichOverflow(UIView *view) {
    if (!objc_getAssociatedObject(view, &kDKRichClipKey)) return;

    view.clipsToBounds = YES;
    objc_setAssociatedObject(view, &kDKRichClipKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static Class DKKnowledgeGradientClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AWEKnowledgeGradientView");
    });
    return cls;
}

// 取图文列表可见渐变层的末色（richBackgroundColor 为底层黑底，不回退）；供探针读取。
UIColor *DKRichBackdropColor(UIViewController *container) {
    Class gradientCls = DKKnowledgeGradientClass();
    UIView *listView =
        ((RichContentContainerViewController *)container).contentListViewController.viewIfLoaded;
    if (!gradientCls || !listView) return nil;

    for (UIView *subview in listView.subviews) {
        if (subview.hidden || ![subview isKindOfClass:gradientCls]) continue;

        CALayer *layer = subview.layer;
        if (![layer isKindOfClass:CAGradientLayer.class]) return nil;

        id last = ((CAGradientLayer *)layer).colors.lastObject;
        return last ? [UIColor colorWithCGColor:(__bridge CGColorRef)last] : nil;
    }
    return nil;
}

// 图文背景渐变仅叠 transform 视觉延伸，不改 frame 以防父布局写回触发布局环；
// 同步放开容器 clipsToBounds 使渐变铺满 Cell。
static void DKSyncRichClips(UIView *view) {
    if (!view) return;

    CGFloat full = DKVideoFullscreenOn() ? DKFullCellHeight(view) : 0.0;
    if (full > CGRectGetHeight(view.bounds) + kDKSignatureTolerance) {
        DKAllowRichOverflow(view);
        return;
    }

    DKRestoreRichOverflow(view);
}

static void DKSyncKnowledgeGradientStretch(UIView *gradient) {
    if (!gradient) return;

    CGFloat height = CGRectGetHeight(gradient.bounds);
    CGFloat full = DKVideoFullscreenOn() ? DKFullCellHeight(gradient) : 0.0;

    if (height > 0.0 && full > height + kDKSignatureTolerance
        && DKApplyVerticalStretch(
            gradient,
            &kDKKnowledgeTransformKey,
            0.0,
            full
        )) {
        [gDKManagedVisualViews addObject:gradient];
        return;
    }

    DKRestoreTransformBaseline(gradient, &kDKKnowledgeTransformKey);
}

// 请求图文集合视图重新布局，由其布局回调同步居中、裁剪与贴底压暗。
static void DKInvalidateRichCollections(UIView *root) {
    static Class collectionCls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ collectionCls = NSClassFromString(@"AWEStoryContainerCollectionView"); });
    for (UIView *child in root.subviews) {
        if (collectionCls && [child isKindOfClass:collectionCls]) {
            [child setNeedsLayout];
        } else {
            DKInvalidateRichCollections(child);
        }
    }
}

// 图文顶层容器：抑制评论区缩窗，并放开裁剪配合背景渐变延伸。
%hook RichContentContainerViewController

- (void)updateShrinkState:(BOOL)shrink insets:(UIEdgeInsets)insets animated:(BOOL)animated {
    // 抑制时直接返回不重传 insets，放行时走裸 %orig 原样透传。
    if (shrink && (DKVideoFullscreenOn() || DKCommentFreezeOn())) return;
    %orig;
}

- (void)updateShrinkState:(BOOL)shrink
                   insets:(UIEdgeInsets)insets
                 animated:(BOOL)animated
        animationDuration:(double)duration {
    if (shrink && (DKVideoFullscreenOn() || DKCommentFreezeOn())) return;
    %orig;
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKSyncRichClips(self.viewIfLoaded);
}

// 转场期间集合视图的布局会撤掉贴底压暗的拉伸，转场结束后不一定再布局，这里补一轮。
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKVideoFullscreenOn()) DKInvalidateRichCollections(self.contentListViewController.viewIfLoaded);
}

%end

%hook AWEKnowledgeGradientView

- (void)layoutSubviews {
    %orig;
    DKSyncKnowledgeGradientStretch(self);
}

%end

#pragma mark - 评论态 HUD 顶部遮罩

// 评论展开时 HUD 顶部会插入安全区高的纯黑遮罩，视频未缩窗时需隐藏。
static char kDKStatusBarCoverHiddenKey;

// 取窗口安全区高度：cell 内视图自身 safeAreaInsets 会随滚动位置变 0。
CGFloat DKHUDStatusBarCoverHeight(UIView *hudView) {
    UIWindow *window = hudView.window;
    return window ? window.safeAreaInsets.top : hudView.safeAreaInsets.top;
}

static UIView *DKFindHUDStatusBarCover(UIView *hudView) {
    CGFloat safeTop = DKHUDStatusBarCoverHeight(hudView);
    CGFloat width = CGRectGetWidth(hudView.bounds);
    if (safeTop <= 1.0 || width <= 0.0) return nil;

    for (UIView *view in hudView.subviews) {
        if (object_getClass(view) != [UIView class]) continue;
        if (!view.opaque || view.hidden) continue;

        CGRect frame = view.frame;
        if (fabs(CGRectGetMinX(frame)) > 1.0
            || fabs(CGRectGetMinY(frame)) > 1.0
            || fabs(CGRectGetWidth(frame) - width) > 1.0
            || fabs(CGRectGetHeight(frame) - safeTop) > 2.0) {
            continue;
        }
        if (DKColorIsOpaqueBlack(view.backgroundColor)) return view;
    }
    return nil;
}

// 视频全屏或评论冻结任一开启即隐藏评论态顶部黑遮罩（含横屏）。
void DKHUDStatusBarCoverSync(UIViewController *interaction) {
    UIView *hudView = interaction.viewIfLoaded;
    if (!hudView) return;

    if (DKVideoFullscreenOn() || DKCommentFreezeOn()) {
        UIView *cover = DKFindHUDStatusBarCover(hudView);
        if (cover) {
            cover.hidden = YES;
            objc_setAssociatedObject(
                cover,
                &kDKStatusBarCoverHiddenKey,
                @YES,
                OBJC_ASSOCIATION_RETAIN_NONATOMIC
            );
        }
        return;
    }

    for (UIView *view in hudView.subviews) {
        if (!objc_getAssociatedObject(view, &kDKStatusBarCoverHiddenKey)) continue;
        view.hidden = NO;
        objc_setAssociatedObject(
            view,
            &kDKStatusBarCoverHiddenKey,
            nil,
            OBJC_ASSOCIATION_RETAIN_NONATOMIC
        );
    }
}

%hook AWEPlayInteractionViewController

- (void)viewDidLayoutSubviews {
    %orig;
    DKHUDStatusBarCoverSync(self);
}

%end

#pragma mark - 底部压暗渐变

%hook AWEDPlayerComponentInteraction

- (void)addGradientViews {
    %orig;
    if (!DKVideoFullscreenOn()) return;

    AWEAwemeModel *model = self.model;
    AWEVideoModel *video = model.video;
    double width = video.width.doubleValue;
    double height = video.height.doubleValue;
    if (model.awemeType == 68 || width <= 0.0 || height <= 0.0 || width <= height) return;

    // 渐变创建后同步宿主显隐判定，覆盖播放器已提前就绪的首次展示。
    [self hideGradientViewIfNeeded:self.playerController];
}

%end

// 底部压暗仅叠 transform 防布局环：视频在自身 layoutSubviews 同步，
// 图文在集合视图排完可见 Cell 后同步，各自持独立标记。

%hook AWEGradientView

- (void)layoutSubviews {
    %orig;

    // 视频：容器高度超出父视图时，将未贴底的压暗拉伸至底边。
    AWEDPlayerViewController_Merge *merge = DKMergeForView(self);
    if (DKMergeIsStretchedTarget(merge)) {
        UIView *container = self.superview;
        CGFloat height = CGRectGetHeight(self.bounds);
        if (container && height > 0.0) {
            CGFloat top = self.center.y - height / 2.0;
            CGFloat containerHeight = CGRectGetHeight(container.bounds);
            if (top > 1.0 && top + height < containerHeight - 1.0) {
                if (DKApplyVerticalStretch(
                    self,
                    &kDKVideoGradientTransformKey,
                    top,
                    containerHeight
                )) {
                    [gDKManagedVisualViews addObject:self];
                    return;
                }
            }
        }
    }

    DKRestoreTransformBaseline(self, &kDKVideoGradientTransformKey);
}

%end

static Class DKGradientClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AWEGradientView");
    });
    return cls;
}

// 图文贴底压暗的结构签名：全宽、贴父底、顶边不在父顶。尺寸随设备和内容布局动态变化。
static BOOL DKIsRichBottomGradient(UIView *view) {
    Class gradientCls = DKGradientClass();
    UIView *parent = view.superview;
    if (!gradientCls || !parent || view.hidden || view.alpha <= 0.01
        || ![view isKindOfClass:gradientCls]) {
        return NO;
    }

    CGFloat parentWidth = CGRectGetWidth(parent.bounds);
    CGFloat parentHeight = CGRectGetHeight(parent.bounds);
    if (parentWidth <= 0.0 || parentHeight <= 0.0) return NO;

    CGRect frame = DKIdentityFrameInSuperview(view);
    CGFloat tolerance = MAX(kDKSignatureTolerance, 1.0);
    return fabs(CGRectGetMinX(frame)) <= tolerance
        && fabs(CGRectGetWidth(frame) - parentWidth) <= tolerance
        && fabs(CGRectGetMaxY(frame) - parentHeight) <= tolerance
        && CGRectGetMinY(frame) > tolerance;
}

static void DKCollectRichBottomGradients(UIView *root, NSMutableArray<UIView *> *output) {
    for (UIView *subview in root.subviews) {
        if (subview.hidden || subview.alpha <= 0.01) continue;
        if (DKIsRichBottomGradient(subview)) {
            [output addObject:subview];
            continue;
        }
        DKCollectRichBottomGradients(subview, output);
    }
}

static NSArray<UIView *> *DKRichBottomGradients(
    AWEStoryContainerCollectionView *collection
) {
    NSMutableArray<UIView *> *gradients = [NSMutableArray array];
    for (UICollectionViewCell *cell in collection.visibleCells) {
        DKCollectRichBottomGradients(cell, gradients);
    }
    return gradients;
}

static BOOL DKViewIsInCollection(UIView *view, UIView *collection) {
    return view == collection || [view isDescendantOfView:collection];
}

static void DKRestoreUnusedRichCollectionState(
    AWEStoryContainerCollectionView *collection,
    NSSet<UIView *> *activeGradients,
    NSSet<UIView *> *activeClipViews
) {
    for (UIView *view in gDKManagedVisualViews.allObjects) {
        if (!DKViewIsInCollection(view, collection)) continue;

        if (objc_getAssociatedObject(view, &kDKRichGradientTransformKey)
            && ![activeGradients containsObject:view]) {
            DKRestoreTransformBaseline(view, &kDKRichGradientTransformKey);
        }
        if (objc_getAssociatedObject(view, &kDKRichClipKey)
            && ![activeClipViews containsObject:view]) {
            DKRestoreRichOverflow(view);
        }
    }
}

static void DKSyncRichCollection(AWEStoryContainerCollectionView *collection) {
    NSArray<UIView *> *media = DKRichContentCenterCollection(collection);
    CGFloat contentHeight = CGRectGetHeight(collection.bounds);
    CGFloat fullHeight = DKVideoFullscreenOn() ? DKFullCellHeight(collection) : 0.0;
    if (contentHeight <= 0.0
        || fullHeight <= contentHeight + kDKSignatureTolerance) {
        DKRestoreUnusedRichCollectionState(collection, [NSSet set], [NSSet set]);
        return;
    }

    NSMutableSet<UIView *> *activeGradients = [NSMutableSet set];
    NSMutableSet<UIView *> *activeClipViews = [NSMutableSet set];
    for (UIView *content in media) {
        UIView *canvas = DKCellContentView(content);
        for (UIView *ancestor = content.superview; ancestor && ancestor != canvas; ancestor = ancestor.superview) {
            DKAllowRichOverflow(ancestor);
            if (objc_getAssociatedObject(ancestor, &kDKRichClipKey)) [activeClipViews addObject:ancestor];
        }
    }
    // 集合视图布局回调里 Cell 还没排版，贴底压暗仍是上一轮按满高摆的位置，先排完再判定。
    for (UICollectionViewCell *cell in collection.visibleCells) [cell layoutIfNeeded];
    for (UIView *gradient in DKRichBottomGradients(collection)) {
        UIView *contentView = DKCellContentView(gradient);
        UIView *parent = gradient.superview;
        if (!contentView || !parent || ![gradient isDescendantOfView:collection]) continue;

        CGRect identityFrame = DKIdentityFrameInSuperview(gradient);
        CGFloat top = [parent convertPoint:identityFrame.origin toView:contentView].y;
        if (!DKApplyVerticalStretch(
            gradient,
            &kDKRichGradientTransformKey,
            top,
            fullHeight
        )) {
            continue;
        }

        [gDKManagedVisualViews addObject:gradient];
        [activeGradients addObject:gradient];

        for (UIView *ancestor = parent; ancestor; ancestor = ancestor.superview) {
            if (ancestor.clipsToBounds
                || objc_getAssociatedObject(ancestor, &kDKRichClipKey)) {
                DKAllowRichOverflow(ancestor);
                [activeClipViews addObject:ancestor];
            }
            if (ancestor == collection) break;
        }
    }

    DKRestoreUnusedRichCollectionState(collection, activeGradients, activeClipViews);
}

NSString *DKRichBottomGradientStats(UIView *collectionView) {
    Class collectionClass = NSClassFromString(@"AWEStoryContainerCollectionView");
    if (!collectionClass || ![collectionView isKindOfClass:collectionClass]) {
        return @"贴底压暗 = (集合视图无效)";
    }

    AWEStoryContainerCollectionView *collection =
        (AWEStoryContainerCollectionView *)collectionView;
    NSArray<UIView *> *gradients = DKRichBottomGradients(collection);
    if (gradients.count == 0) return @"贴底压暗 = (未命中)";

    UIView *gradient = gradients.firstObject;
    UIView *contentView = DKCellContentView(gradient);
    UIView *parent = gradient.superview;
    CGFloat bottom = 0.0;
    if (contentView && parent) {
        bottom = [parent convertPoint:
            CGPointMake(0.0, CGRectGetMaxY(gradient.frame))
            toView:contentView
        ].y;
    }

    NSUInteger clipping = 0;
    for (UIView *ancestor = parent; ancestor; ancestor = ancestor.superview) {
        if (ancestor.clipsToBounds) clipping++;
        if (ancestor == collection) break;
    }

    return [NSString stringWithFormat:
        @"贴底压暗 × %lu  frame=%@  bounds=%@  transform=%@  "
         "底边=%.1f/%.1f  裁剪阻断=%lu",
        (unsigned long)gradients.count,
        NSStringFromCGRect(gradient.frame),
        NSStringFromCGRect(gradient.bounds),
        NSStringFromCGAffineTransform(gradient.transform),
        bottom,
        contentView ? CGRectGetHeight(contentView.bounds) : 0.0,
        (unsigned long)clipping
    ];
}

%hook AWEStoryContainerCollectionView

- (void)layoutSubviews {
    %orig;
    DKSyncRichCollection(self);
}

%end

#pragma mark - 直播预览 HUD

// 直播预览 HUD 抬升：视频表撑高后，4 层容器的具名槽位 controlContainer 与 bottomDarkWatermark
// 随容器底边下移进入悬浮底栏区域。仅叠 transform 抬回原位——改根视图 frame 会与 IESLive 布局
// 互相写回导致主线程卡死；抬升量只取决于「Cell 满高 − 表原高」，不依赖子节点插入时机。

static Class DKLivePreStreamContainerClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AWELivePreStream4LayerContainerView");
    });
    return cls;
}

static NSUInteger gLiftRuns = 0;
static NSUInteger gLiftTakeovers = 0;

NSString *DKLiveChromeLiftStats(void) {
    return [NSString stringWithFormat:@"容器布局 跑=%lu 接管=%lu",
            (unsigned long)gLiftRuns, (unsigned long)gLiftTakeovers];
}

// 抬升量 = Cell 满高 − 表原高；表未撑高或容器尚未长高至满高时返回 0。
static CGFloat DKLiveChromeLift(UIView *container) {
    NSNumber *original = DKVideoFeedTableOriginalHeight(DKFeedTableForView(container));
    UIView *contentView = DKCellContentView(container);
    if (!original || !contentView) return 0.0;

    CGFloat full = CGRectGetHeight(contentView.bounds);
    if (CGRectGetHeight(container.bounds) < full - kDKSignatureTolerance) return 0.0;
    return full - original.doubleValue;
}

// 取容器坐标系下的 identity 底边，避免自身 transform 污染判定。
static CGFloat DKLiveChromeBottom(UIView *view, UIView *container) {
    CGRect frame = DKIdentityFrameInSuperview(view);
    return [view.superview convertPoint:CGPointMake(0.0, CGRectGetMaxY(frame))
                                 toView:container].y;
}

// 暗水印独立排版，仅在落入表撑高区段时抬升。
static BOOL DKLiveWatermarkNeedsLift(UIImageView *watermark, UIView *container, CGFloat lift) {
    if (!watermark || watermark.hidden || lift <= kDKSignatureTolerance) return NO;
    return DKLiveChromeBottom(watermark, container)
        > CGRectGetHeight(container.bounds) - lift + kDKSignatureTolerance;
}

static void DKApplyLiveLift(UIView *target, CGFloat lift, BOOL wanted) {
    if (!target) return;

    BOOL managed = objc_getAssociatedObject(target, &kDKLiveChromeTransformKey) != nil;
    if (wanted && DKApplyVerticalLift(target, &kDKLiveChromeTransformKey, lift)) {
        [gDKManagedVisualViews addObject:target];
        if (!managed) gLiftTakeovers++;
        return;
    }
    DKRestoreTransformBaseline(target, &kDKLiveChromeTransformKey);
}

static void DKSyncLiveChrome(AWELivePreStream4LayerContainerView *container) {
    gLiftRuns++;

    CGFloat lift = DKVideoFullscreenOn() ? DKLiveChromeLift(container) : 0.0;
    UIImageView *watermark = container.bottomDarkWatermark;

    DKApplyLiveLift(container.controlContainer, lift, lift > kDKSignatureTolerance);
    DKApplyLiveLift(watermark, lift, DKLiveWatermarkNeedsLift(watermark, container, lift));
}

static NSString *DKLiveSlotDesc(UIView *slot) {
    if (!slot) return @"(nil)";
    return [NSString stringWithFormat:@"%@ %p %@",
            NSStringFromClass(slot.class), slot, NSStringFromCGRect(slot.frame)];
}

static NSString *DKLiveLiftDesc(UIView *target, UIView *contentView) {
    if (!target) return @"(nil)\n";

    CGFloat bottom = contentView
        ? [target.superview convertPoint:CGPointMake(0.0, CGRectGetMaxY(target.frame))
                                  toView:contentView].y
        : 0.0;
    return [NSString stringWithFormat:@"%@ %p  identity=%@  ty=%.1f  实际底边=%.1f\n",
            NSStringFromClass(target.class), target,
            NSStringFromCGRect(DKIdentityFrameInSuperview(target)),
            target.transform.ty, bottom];
}

NSString *DKLiveChromeStats(UIView *view) {
    Class containerCls = DKLivePreStreamContainerClass();
    if (!containerCls || ![view isKindOfClass:containerCls]) return @"  (不是 4 层容器)\n";

    AWELivePreStream4LayerContainerView *container =
        (AWELivePreStream4LayerContainerView *)view;
    UIView *contentView = DKCellContentView(container);
    NSNumber *original = DKVideoFeedTableOriginalHeight(DKFeedTableForView(container));

    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"  容器高=%.1f  Cell 满高=%.1f  表原高=%@  位移=%.1f\n",
     CGRectGetHeight(container.bounds),
     contentView ? CGRectGetHeight(contentView.bounds) : 0.0,
     original ? [NSString stringWithFormat:@"%.1f", original.doubleValue] : @"(未撑高)",
     DKLiveChromeLift(container)];
    [out appendFormat:@"  left    = %@\n", DKLiveSlotDesc(container.leftContainer)];
    [out appendFormat:@"  center  = %@\n", DKLiveSlotDesc(container.centerContainer)];
    [out appendFormat:@"  bottom  = %@\n", DKLiveSlotDesc(container.bottomContainer)];
    [out appendFormat:@"  渐变层  = %@\n", DKLiveSlotDesc(container.gradientContainerView)];
    [out appendFormat:@"  控制层  = %@", DKLiveLiftDesc(container.controlContainer, contentView)];
    [out appendFormat:@"  暗水印  = %@", DKLiveLiftDesc(container.bottomDarkWatermark, contentView)];
    return out;
}

%hook AWELivePreStream4LayerContainerView

- (void)layoutSubviews {
    %orig;
    DKSyncLiveChrome(self);
}

%end

static void DKPageChromeVisualRestore(void) {
    for (UIView *view in gDKManagedVisualViews.allObjects) {
        DKRestoreTransformBaseline(view, &kDKKnowledgeTransformKey);
        DKRestoreTransformBaseline(view, &kDKRichGradientTransformKey);
        DKRestoreTransformBaseline(view, &kDKVideoGradientTransformKey);
        DKRestoreTransformBaseline(view, &kDKLiveChromeTransformKey);
        DKRestoreRichOverflow(view);
    }
    [gDKManagedVisualViews removeAllObjects];
}

%ctor {
    gDKManagedVisualViews = [NSHashTable weakObjectsHashTable];
    DKVideoFullscreenRegisterRestore(DKPageChromeVisualRestore);
}
