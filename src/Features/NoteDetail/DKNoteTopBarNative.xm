// DKNoteTopBarNative.xm — 图文详情页顶栏的原生 UIKit 样式：读取部件、跟随原生淡化动画切态，并登记玻璃命中。
#import "DKGlassGuard.h"
#import "DKLayoutVariant.h"
#import "DKNoteDetailGlassShared.h"
#import "DKNoteTopBarGlass.h"
#import "DKViewAdjust.h"

#import <objc/runtime.h>

@interface DKNoteNativeTopBar : UIView @end
@interface DKNoteAuthorContainer : UIView @end

@interface DKNoteRelationButton : UIButton
@property (nonatomic, strong) id relationItem;
@end

static DKLayoutVariant *gDKNoteNativeVariant;
static Class gDKNoteAuthorClass;
static Class gDKNoteRecommendClass;
static Class gDKNoteSegmentedClass;
static Class gDKNoteSegmentedCellClass;
static Class gDKNoteIndicatorClass;
static Class gDKNoteRelationClass;
static char kDKNoteNativeStateKey;

// 内容容器两端为返回与搜索图标，中部容器承载三个相互淡化的状态视图，栏底有一条分隔线。
@interface DKNoteNativeParts : NSObject
@property (nonatomic, weak) UIImageView *back;
@property (nonatomic, weak) UIImageView *search;
@property (nonatomic, weak) UIView *author;
@property (nonatomic, weak) UIImageView *avatar;
@property (nonatomic, weak) UILabel *name;
@property (nonatomic, weak) DKNoteRelationButton *follow;
@property (nonatomic, weak) UIView *recommend;
@property (nonatomic, weak) UILabel *title;
@property (nonatomic, weak) UIView *segmented;
@property (nonatomic, weak) UIView *indicator;
@property (nonatomic, weak) UIView *separator;
- (UIView *)visibleMiddle;
@end

@implementation DKNoteNativeParts
- (UIView *)visibleMiddle {
    UIView *visible = nil;
    CGFloat alpha = 0.01;
    UIView *candidates[] = {self.author, self.recommend, self.segmented};
    for (UIView *candidate : candidates) {
        if (candidate.hidden || candidate.alpha <= alpha) continue;
        visible = candidate;
        alpha = candidate.alpha;
    }
    return visible;
}
@end

@interface DKNoteNativeState : NSObject
@property (nonatomic, strong) DKNoteNativeParts *parts;
@property (nonatomic, weak) UIView *middle;
@property (nonatomic, weak) DKNoteRelationButton *borderlessFollow;
@property (nonatomic) BOOL layingOut;
@end
@implementation DKNoteNativeState
@end

static DKNoteNativeState *DKNoteNativeStateFor(UIView *bar) {
    return bar ? objc_getAssociatedObject(bar, &kDKNoteNativeStateKey) : nil;
}

static UIView *DKNoteNativeBarForView(UIView *view) {
    for (UIView *node = view.superview; node; node = node.superview) {
        if ([node isKindOfClass:gDKNoteNativeVariant.hostClass]) return node;
    }
    return nil;
}

static DKNoteNativeParts *DKNoteReadNativeParts(UIView *bar) {
    DKNoteNativeParts *parts = [DKNoteNativeParts new];
    UIView *content = nil;
    for (UIView *child in bar.subviews) {
        UIImageView *left = nil;
        UIImageView *right = nil;
        for (UIView *item in child.subviews) {
            if (![item isKindOfClass:UIImageView.class]) continue;
            UIImageView *image = (UIImageView *)item;
            CGFloat x = CGRectGetMidX(DKAdjustLayoutFrame(image));
            if (!left || x < CGRectGetMidX(DKAdjustLayoutFrame(left))) left = image;
            if (!right || x > CGRectGetMidX(DKAdjustLayoutFrame(right))) right = image;
        }
        if (left && right && left != right) {
            content = child;
            parts.back = left;
            parts.search = right;
            break;
        }
    }
    if (!content) return nil;

    for (UIView *child in bar.subviews) {
        if (child == content || child.class != UIView.class) continue;
        CGRect frame = DKAdjustLayoutFrame(child);
        if (CGRectGetHeight(frame) > 0.0 && CGRectGetHeight(frame) <= 1.0
            && CGRectGetWidth(frame) >= CGRectGetWidth(bar.bounds)
            && CGRectGetMaxY(frame) >= CGRectGetMaxY(bar.bounds) - 1.0) {
            parts.separator = child;
            break;
        }
    }

    for (UIView *container in content.subviews) {
        for (UIView *item in container.subviews) {
            if ([item isKindOfClass:gDKNoteAuthorClass]) parts.author = item;
            else if ([item isKindOfClass:gDKNoteRecommendClass]) parts.recommend = item;
            else if ([item isKindOfClass:gDKNoteSegmentedClass]) parts.segmented = item;
        }
    }
    for (UIView *item in parts.author.subviews) {
        if ([item isKindOfClass:UIImageView.class]) parts.avatar = (UIImageView *)item;
        else if ([item isKindOfClass:UILabel.class]) parts.name = (UILabel *)item;
        else if ([item isKindOfClass:gDKNoteRelationClass]) parts.follow = (DKNoteRelationButton *)item;
    }
    for (UIView *item in parts.recommend.subviews) {
        if ([item isKindOfClass:UILabel.class]) parts.title = (UILabel *)item;
    }
    for (UIView *container in parts.segmented.subviews) {
        if (![container isKindOfClass:UICollectionView.class]) continue;
        for (UIView *item in container.subviews) {
            if ([item isKindOfClass:gDKNoteIndicatorClass]) parts.indicator = item;
        }
    }
    return parts;
}

static UILabel *DKNoteFirstLabel(UIView *view) {
    for (UIView *child in view.subviews) {
        if (child.hidden) continue;
        if ([child isKindOfClass:UILabel.class]) return (UILabel *)child;
        UILabel *label = DKNoteFirstLabel(child);
        if (label) return label;
    }
    return nil;
}

static DKNoteTopBarParts *DKNoteNativeModel(UIView *bar, DKNoteNativeParts *native, UIView *middle) {
    DKNoteTopBarParts *parts = [DKNoteTopBarParts new];
    parts.state = !middle ? DKNoteTopBarStateEmpty
        : middle == native.author ? DKNoteTopBarStateAuthor
        : middle == native.recommend ? DKNoteTopBarStateTitle : DKNoteTopBarStateSegmented;
    parts.back = [DKNoteTopBarElement iconWithView:native.back];
    parts.search = [DKNoteTopBarElement iconWithView:native.search];
    parts.avatar = [DKNoteTopBarElement elementWithView:native.avatar];
    parts.name = [DKNoteTopBarElement textWithView:native.name];
    parts.follow = [DKNoteTopBarElement elementWithView:native.follow];
    parts.title = [DKNoteTopBarElement textWithView:native.title];
    NSMutableArray<DKNoteTopBarElement *> *segments = [NSMutableArray array];
    for (UIView *container in native.segmented.subviews) {
        if (![container isKindOfClass:UICollectionView.class]) continue;
        for (UIView *cell in container.subviews) {
            if (![cell isKindOfClass:gDKNoteSegmentedCellClass] || cell.hidden) continue;
            DKNoteTopBarElement *segment = [DKNoteTopBarElement elementWithView:cell text:DKNoteFirstLabel(cell)];
            if (segment) [segments addObject:segment];
        }
    }
    parts.segments = segments;
    NSMutableArray<UIView *> *decorations = [NSMutableArray arrayWithCapacity:2];
    if (native.separator) [decorations addObject:native.separator];
    if (native.indicator) [decorations addObject:native.indicator];
    parts.decorations = decorations;
    parts.listPinned = DKNoteSingleTabCollapsed(bar);
    return parts;
}

// 关注按钮的边框由玻璃取代；交还时重设关系模型，按钮按当前关注态重画边框。
static void DKNoteClearFollowBorder(DKNoteNativeState *state, DKNoteRelationButton *follow) {
    DKNoteRelationButton *cleared = state.borderlessFollow;
    if (cleared && cleared != follow) {
        state.borderlessFollow = nil;
        cleared.relationItem = cleared.relationItem;
    }
    if (!follow || follow.layer.borderWidth == 0.0) return;
    follow.layer.borderWidth = 0.0;
    state.borderlessFollow = follow;
}

static void DKNoteSetNativeHits(UIView *bar, NSArray<DKNoteTopBarSlot *> *slots) {
    NSMutableArray<DKNoteGlassHit *> *hits = [NSMutableArray arrayWithCapacity:slots.count];
    for (DKNoteTopBarSlot *slot in slots) [hits addObject:[DKNoteGlassHit hitWithRect:slot.frame target:slot.view]];
    DKNoteSetGlassHits(bar, hits);
}

static void DKNoteRestoreNativeTopBar(UIView *bar) {
    DKNoteNativeState *state = DKNoteNativeStateFor(bar);
    if (!state) return;
    DKNoteTopBarRestore(bar);
    DKNoteSetGlassHits(bar, nil);
    objc_setAssociatedObject(bar, &kDKNoteNativeStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKNoteClearFollowBorder(state, nil);
    DKNoteResetSingleTab(bar);
}

static CAPropertyAnimation *DKNoteOpacityAnimation(UIView *view) {
    for (NSString *key in view.layer.animationKeys) {
        CAAnimation *animation = [view.layer animationForKey:key];
        if ([animation isKindOfClass:CAPropertyAnimation.class]
            && [((CAPropertyAnimation *)animation).keyPath isEqualToString:@"opacity"]
            && animation.duration > 0.0) return (CAPropertyAnimation *)animation;
    }
    return nil;
}

static UIViewPropertyAnimator *DKNoteAnimatorMatching(CAPropertyAnimation *opacity) {
    CAMediaTimingFunction *curve = opacity.timingFunction ?: [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionDefault];
    float first[2], second[2];
    [curve getControlPointAtIndex:1 values:first];
    [curve getControlPointAtIndex:2 values:second];
    UICubicTimingParameters *timing = [[UICubicTimingParameters alloc]
        initWithControlPoint1:CGPointMake(first[0], first[1]) controlPoint2:CGPointMake(second[0], second[1])];
    return [[UIViewPropertyAnimator alloc] initWithDuration:opacity.duration timingParameters:timing];
}

API_AVAILABLE(ios(26.0))
static void DKNoteSyncNativeTopBar(UIView *bar) {
    DKNoteNativeState *state = DKNoteNativeStateFor(bar);
    if (state.layingOut || DKNoteTopBarSyncing(bar)) return;
    if (!DKNoteGlassEnabled()) {
        DKNoteRestoreNativeTopBar(bar);
        return;
    }
    if (!state) {
        state = [DKNoteNativeState new];
        objc_setAssociatedObject(bar, &kDKNoteNativeStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 栏的布局回调先于子树执行，子视图此刻仍是上一轮或初始 frame；读取几何前先排好整棵子树。
    state.layingOut = YES;
    [bar.subviews makeObjectsPerformSelector:@selector(layoutIfNeeded)];
    state.layingOut = NO;
    DKNoteNativeParts *parts = DKNoteReadNativeParts(bar);
    if (!parts) {
        DKLayoutVariantUnrecognized(gDKNoteNativeVariant, bar, @"栏内没有左右各一个图标的内容容器（返回、搜索）");
        DKNoteRestoreNativeTopBar(bar);
        return;
    }
    DKLayoutVariantRecognized(gDKNoteNativeVariant, bar);

    UIView *previous = state.middle;
    UIView *middle = parts.visibleMiddle;
    BOOL changed = state.parts && middle != previous;
    state.parts = parts;
    state.middle = middle;
    DKNoteClearFollowBorder(state, parts.follow);
    DKNoteTopBarParts *model = DKNoteNativeModel(bar, parts, middle);
    BOOL inherited = UIView.inheritedAnimationDuration > 0.0;
    if (changed && !inherited) {
        // 原生用透明度动画切换中部状态，玻璃形变按同一时长与曲线进行。
        CAPropertyAnimation *opacity = DKNoteOpacityAnimation(middle) ?: DKNoteOpacityAnimation(previous);
        if (opacity) {
            UIViewPropertyAnimator *animator = DKNoteAnimatorMatching(opacity);
            [animator addAnimations:^{ DKNoteSetNativeHits(bar, DKNoteTopBarApply(bar, model, YES)); }];
            [animator startAnimation];
            return;
        }
    }
    DKNoteSetNativeHits(bar, DKNoteTopBarApply(bar, model, changed && inherited));
}

static void DKNoteResyncNativeTopBar(UIView *bar) {
    if (@available(iOS 26.0, *)) DKNoteSyncNativeTopBar(bar);
}

UILabel *DKNoteNativeTitleLabel(UIView *bar) {
    return DKNoteNativeStateFor(bar).parts.title;
}

%group DKNoteNativeTopBarHooks
%hook DKNoteNativeTopBar
- (void)layoutSubviews {
    %orig;
    if (!NSThread.isMainThread) return;
    DKNoteTopBarTrack(self, ^(UIView *host) { DKNoteResyncNativeTopBar(host); });
    DKNoteResyncNativeTopBar(self);
}

- (void)animatedChange:(NSInteger)type {
    %orig;
    if (!NSThread.isMainThread || !DKNoteGlassEnabled()) return;
    DKNoteNativeState *state = DKNoteNativeStateFor(self);
    if (state.parts.visibleMiddle != state.middle) DKNoteResyncNativeTopBar(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *result = %orig;
    return result && NSThread.isMainThread ? DKNoteGlassTargetAtPoint(self, point) ?: result : result;
}
%end
%end

%group DKNoteAuthorLayoutHooks
%hook DKNoteAuthorContainer
// 作者区在栏布局之后的独立布局轮里才排定头像、昵称与关注，排定后重新同步所属顶栏。
- (void)layoutSubviews {
    %orig;
    if (!NSThread.isMainThread) return;
    UIView *bar = DKNoteNativeBarForView(self);
    if (DKNoteNativeStateFor(bar)) DKNoteResyncNativeTopBar(bar);
}
%end
%end

%group DKNoteRelationButtonHooks
%hook DKNoteRelationButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (%orig) return YES;
    if (!NSThread.isMainThread) return NO;
    // UIButton 松手时再次判断是否在按钮内，沿用顶栏的玻璃命中范围。
    UIView *bar = DKNoteNativeBarForView(self);
    return bar && DKNoteGlassTargetAtPoint(bar, [self convertPoint:point toView:bar]) == self;
}
%end
%end

%ctor {
    gDKNoteNativeVariant = DKLayoutVariantRegister(kDKNoteTopBarFeature, @"原生 UIKit",
                                                   @"AWEKnowledgeRichContentImpl.FullPageFeedTopBarView");
    Class barClass = gDKNoteNativeVariant.hostClass;
    if (!DKGlassOSAvailable() || !barClass) return;
    gDKNoteAuthorClass = objc_getClass("_TtCC27AWEKnowledgeRichContentImpl22FullPageFeedTopBarView19AuthorContainerView");
    gDKNoteRecommendClass = objc_getClass("_TtCC27AWEKnowledgeRichContentImpl22FullPageFeedTopBarView22RecommendContainerView");
    gDKNoteSegmentedClass = objc_getClass("IESSegmentedControl");
    gDKNoteSegmentedCellClass = objc_getClass("IESSegmentedItemCell");
    gDKNoteIndicatorClass = objc_getClass("IESSegmentedIndicator");
    Class relationClass = objc_getClass("AWEKnowledgeRichContentImpl.FullPageFeedRelationButton");
    if (class_getInstanceMethod(relationClass, @selector(setRelationItem:))
        && class_getInstanceMethod(relationClass, @selector(relationItem))) gDKNoteRelationClass = relationClass;
    %init(DKNoteNativeTopBarHooks, DKNoteNativeTopBar=barClass);
    DKNoteEnableSingleTabTitle(barClass);
    if (gDKNoteAuthorClass) %init(DKNoteAuthorLayoutHooks, DKNoteAuthorContainer=gDKNoteAuthorClass);
    if (gDKNoteRelationClass) %init(DKNoteRelationButtonHooks, DKNoteRelationButton=gDKNoteRelationClass);
}
