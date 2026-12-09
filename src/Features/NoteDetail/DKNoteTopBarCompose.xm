// DKNoteTopBarCompose.xm — 图文详情页顶栏的 KMP Compose 样式：按渲染子视图类型读出部件，玻璃上的触摸换算回 Compose 布局坐标。
#import "DKComposeTouchRemap.h"
#import "DKGlassGuard.h"
#import "DKLayoutVariant.h"
#import "DKNoteDetailGlassShared.h"
#import "DKNoteTopBarGlass.h"
#import "DKViewAdjust.h"

#import <objc/runtime.h>

static DKLayoutVariant *gDKNoteComposeVariant;
static Class gDKNoteRenderClass;
static Class gDKNoteInheritedClass;
static Class gDKNoteDrawingClass;
static Class gDKNoteShapeClass;
static Class gDKNoteNodeClass;
static Class gDKNoteGraphicsClass;

static UIView *DKNoteComposeBarForRenderView(UIView *renderView) {
    for (UIView *node = renderView.superview; node; node = node.superview) {
        if ([node isKindOfClass:gDKNoteComposeVariant.hostClass]) return node;
    }
    return nil;
}

static UIView *DKNoteComposeRenderView(UIView *view) {
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:gDKNoteRenderClass]) return child;
        UIView *found = DKNoteComposeRenderView(child);
        if (found) return found;
    }
    return nil;
}

static NSArray<UIView *> *DKNoteSortedByX(NSArray<UIView *> *views) {
    return [views sortedArrayUsingComparator:^NSComparisonResult(UIView *lhs, UIView *rhs) {
        CGFloat a = CGRectGetMinX(DKAdjustLayoutFrame(lhs)), b = CGRectGetMinX(DKAdjustLayoutFrame(rhs));
        return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
    }];
}

// 渲染视图的直接子视图按类归组，各组自左向右排列：带裁剪的控件为 _InheritedView，文字为 CGDrawingView，
// 关注胶囊为形状视图，分页指示条包在渲染节点视图里，分隔线为图形视图。
@interface DKNoteComposeChildren : NSObject
@property (nonatomic, copy) NSArray<UIView *> *controls;
@property (nonatomic, copy) NSArray<UIView *> *texts;
@property (nonatomic, copy) NSArray<UIView *> *shapes;
@property (nonatomic, copy) NSArray<UIView *> *nodes;
@property (nonatomic, copy) NSArray<UIView *> *graphics;
@end
@implementation DKNoteComposeChildren
@end

static DKNoteComposeChildren *DKNoteComposeClassify(NSArray<UIView *> *views) {
    NSMutableArray<UIView *> *controls = [NSMutableArray array];
    NSMutableArray<UIView *> *texts = [NSMutableArray array];
    NSMutableArray<UIView *> *shapes = [NSMutableArray array];
    NSMutableArray<UIView *> *nodes = [NSMutableArray array];
    NSMutableArray<UIView *> *graphics = [NSMutableArray array];
    for (UIView *child in views) {
        if ([child isKindOfClass:gDKNoteInheritedClass]) [controls addObject:child];
        else if ([child isKindOfClass:gDKNoteDrawingClass]) [texts addObject:child];
        else if ([child isKindOfClass:gDKNoteShapeClass]) [shapes addObject:child];
        else if ([child isKindOfClass:gDKNoteNodeClass]) [nodes addObject:child];
        else if ([child isKindOfClass:gDKNoteGraphicsClass]) [graphics addObject:child];
    }
    DKNoteComposeChildren *children = [DKNoteComposeChildren new];
    children.controls = DKNoteSortedByX(controls);
    children.texts = DKNoteSortedByX(texts);
    children.shapes = shapes;
    children.nodes = nodes;
    children.graphics = graphics;
    return children;
}

// 作者态：返回、头像、搜索三个控件，至多一个关注胶囊。关注胶囊与其中的「关注」文字是两个视图，按胶囊整体移动；
// 胶囊外最靠左的文字是昵称。
static DKNoteTopBarParts *DKNoteReadComposeAuthor(DKNoteComposeChildren *children) {
    if (children.controls.count != 3 || children.shapes.count > 1 || children.nodes.count) return nil;
    DKNoteTopBarParts *parts = [DKNoteTopBarParts new];
    parts.state = DKNoteTopBarStateAuthor;
    parts.back = [DKNoteTopBarElement iconWithView:children.controls[0]];
    parts.avatar = [DKNoteTopBarElement elementWithView:children.controls[1]];
    parts.search = [DKNoteTopBarElement iconWithView:children.controls[2]];

    UIView *shape = children.shapes.firstObject;
    CGRect shapeFrame = shape ? DKAdjustLayoutFrame(shape) : CGRectNull;
    NSMutableArray<UIView *> *followTexts = [NSMutableArray array];
    for (UIView *text in children.texts) {
        CGRect frame = DKAdjustLayoutFrame(text);
        if (shape && CGRectContainsPoint(shapeFrame, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)))) {
            [followTexts addObject:text];
        } else if (!parts.name) {
            parts.name = [DKNoteTopBarElement textWithView:text];
        }
    }
    if (shape) {
        parts.follow = [DKNoteTopBarElement elementWithView:shape];
        parts.follow.companions = followTexts;
    }
    parts.decorations = shape ? [children.graphics arrayByAddingObject:shape] : children.graphics;
    return parts;
}

// 分段态：返回、搜索两个控件，中间的文字为分页标签，选中指示条随选中标签移动。
static DKNoteTopBarParts *DKNoteReadComposeSegmented(DKNoteComposeChildren *children) {
    if (children.controls.count != 2 || children.shapes.count || !children.texts.count) return nil;
    DKNoteTopBarParts *parts = [DKNoteTopBarParts new];
    parts.state = DKNoteTopBarStateSegmented;
    parts.back = [DKNoteTopBarElement iconWithView:children.controls[0]];
    parts.search = [DKNoteTopBarElement iconWithView:children.controls[1]];
    NSMutableArray<DKNoteTopBarElement *> *segments = [NSMutableArray arrayWithCapacity:children.texts.count];
    for (UIView *text in children.texts) [segments addObject:[DKNoteTopBarElement textWithView:text]];
    parts.segments = segments;
    parts.decorations = [children.graphics arrayByAddingObjectsFromArray:children.nodes];
    return parts;
}

// 读出 views 所示的一态；middle 为该态的中部部件（除返回、搜索与分隔线外），切态时整组退场。
static DKNoteTopBarParts *DKNoteReadComposeViews(NSArray<UIView *> *views, NSHashTable<UIView *> **middle,
                                                 NSString **failure) {
    DKNoteComposeChildren *children = DKNoteComposeClassify(views);
    DKNoteTopBarParts *parts = DKNoteReadComposeAuthor(children) ?: DKNoteReadComposeSegmented(children);
    if (!parts) {
        *failure = [NSString stringWithFormat:@"中部状态未适配：控件 %lu、文字 %lu、形状 %lu、渲染节点 %lu、图形 %lu",
                    (unsigned long)children.controls.count, (unsigned long)children.texts.count,
                    (unsigned long)children.shapes.count, (unsigned long)children.nodes.count,
                    (unsigned long)children.graphics.count];
        return nil;
    }
    *middle = [NSHashTable weakObjectsHashTable];
    for (NSArray<UIView *> *group in @[children.controls, children.texts, children.shapes, children.nodes]) {
        for (UIView *view in group) [*middle addObject:view];
    }
    [*middle removeObject:parts.back.view];
    [*middle removeObject:parts.search.view];
    return parts;
}

// 上一次识别出的态，及切态时正在退场的上一态中部部件。
@interface DKNoteComposeState : NSObject
@property (nonatomic) DKNoteTopBarState state;
@property (nonatomic, strong) NSHashTable<UIView *> *middle;
@property (nonatomic, strong) NSHashTable<UIView *> *leaving;
@end
@implementation DKNoteComposeState
@end

static char kDKNoteComposeStateKey;

static NSArray<UIView *> *DKNoteComposeExcluding(NSArray<UIView *> *views, NSHashTable<UIView *> *excluded) {
    if (!excluded.count) return views;
    return [views filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UIView *view, NSDictionary *bindings) {
        return ![excluded containsObject:view];
    }]];
}

static NSHashTable<UIView *> *DKNoteComposePresent(NSHashTable<UIView *> *views, NSArray<UIView *> *children) {
    NSHashTable<UIView *> *present = [NSHashTable weakObjectsHashTable];
    for (UIView *view in children) {
        if ([views containsObject:view]) [present addObject:view];
    }
    return present;
}

// 切态时 Compose 先加入新态部件，交叉淡化后才移除上一态的中部部件，其间两态并存：
// 先排除仍在退场的部件再读；整组读不出时，把上一态的中部部件视为退场再读一次。
static DKNoteTopBarParts *DKNoteReadComposeParts(UIView *renderView, DKNoteComposeState *state,
                                                 NSHashTable<UIView *> **middle, NSHashTable<UIView *> **leaving,
                                                 NSString **failure) {
    NSArray<UIView *> *children = renderView.subviews;
    *leaving = DKNoteComposePresent(state.leaving, children);
    DKNoteTopBarParts *parts = DKNoteReadComposeViews(DKNoteComposeExcluding(children, *leaving), middle, failure);
    if (parts || (*leaving).count) return parts;
    *leaving = DKNoteComposePresent(state.middle, children);
    if (!(*leaving).count) return nil;
    return DKNoteReadComposeViews(DKNoteComposeExcluding(children, *leaving), middle, failure);
}

// 切态玻璃形变时长，与 Compose 新旧部件的交叉淡化同步。
static const NSTimeInterval kDKNoteComposeMorphDuration = 0.2;

API_AVAILABLE(ios(26.0))
static void DKNoteSyncComposeTopBar(UIView *bar, UIView *renderView) {
    if (DKNoteTopBarSyncing(bar)) return;
    UIView *touchView = DKComposeTouchView(renderView);
    DKNoteComposeState *state = objc_getAssociatedObject(bar, &kDKNoteComposeStateKey);
    DKNoteTopBarParts *parts = nil;
    NSHashTable<UIView *> *middle = nil;
    NSHashTable<UIView *> *leaving = nil;
    if (DKNoteGlassEnabled()) {
        NSString *failure = @"渲染视图上方没有 Compose 触摸视图";
        parts = touchView ? DKNoteReadComposeParts(renderView, state, &middle, &leaving, &failure) : nil;
        if (parts) DKLayoutVariantRecognized(gDKNoteComposeVariant, bar);
        else DKLayoutVariantUnrecognized(gDKNoteComposeVariant, bar, failure);
    }
    if (!parts) {
        // 未适配的中部状态整栏交还原生，栏底色与裁剪恢复，内容不再透到标签下。
        objc_setAssociatedObject(bar, &kDKNoteComposeStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKNoteTopBarRestore(bar);
        DKNoteResetSingleTab(bar);
        DKComposeSetTouchRegions(touchView, nil);
        return;
    }
    // 没有标题态：单分页列表吸顶后保持当前态，由引擎淡出正文。
    parts.listPinned = DKNoteSingleTabCollapsed(bar);

    BOOL morph = state && state.state != parts.state;
    if (!state) {
        state = [DKNoteComposeState new];
        objc_setAssociatedObject(bar, &kDKNoteComposeStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.state = parts.state;
    state.middle = middle;
    state.leaving = leaving;
    parts.retained = leaving.allObjects;

    __block NSArray<DKNoteTopBarSlot *> *slots = nil;
    if (morph) {
        [UIView animateWithDuration:kDKNoteComposeMorphDuration delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseInOut
                         animations:^{ slots = DKNoteTopBarApply(bar, parts, YES); }
                         completion:nil];
    } else {
        slots = DKNoteTopBarApply(bar, parts, NO);
    }
    NSMutableArray<DKComposeTouchRegion *> *regions = [NSMutableArray arrayWithCapacity:slots.count];
    for (DKNoteTopBarSlot *slot in slots) {
        [regions addObject:[DKComposeTouchRegion regionWithRect:slot.frame target:slot.layoutCenter
                                                     sourceView:bar touchView:touchView]];
    }
    DKComposeSetTouchRegions(touchView, regions);
}

static void DKNoteComposeTopBarLayout(UIView *renderView) {
    UIView *bar = DKNoteComposeBarForRenderView(renderView);
    if (!bar) return;
    DKNoteTopBarTrack(bar, ^(UIView *host) {
        UIView *render = DKNoteComposeRenderView(host);
        if (!render) return;
        if (@available(iOS 26.0, *)) DKNoteSyncComposeTopBar(host, render);
    });
    DKComposeSetContentObserver(renderView, ^(UIView *view) { DKNoteComposeTopBarLayout(view); });
    if (@available(iOS 26.0, *)) DKNoteSyncComposeTopBar(bar, renderView);
}

%ctor {
    gDKNoteComposeVariant = DKLayoutVariantRegister(kDKNoteTopBarFeature, @"KMP Compose",
                                                    @"AWEUGCKMPImpl.FullPageFeedKMPTopBarView");
    if (!DKGlassOSAvailable() || !gDKNoteComposeVariant.hostClass) return;
    gDKNoteRenderClass = objc_getClass("DanceUICompose.ComposeRenderingUIViewImpl");
    gDKNoteInheritedClass = objc_getClass("DanceUI._InheritedView");
    gDKNoteDrawingClass = objc_getClass("DanceUI.CGDrawingView");
    gDKNoteShapeClass = objc_getClass("DanceUI._UIShapeHitTestingView");
    gDKNoteNodeClass = objc_getClass("DanceUI._RenderNodeLayerView");
    gDKNoteGraphicsClass = objc_getClass("DanceUI._UIGraphicsView");
    if (!gDKNoteRenderClass || !gDKNoteInheritedClass || !gDKNoteDrawingClass) return;
    DKComposeObserveRenderLayout(^(UIView *renderView) { DKNoteComposeTopBarLayout(renderView); });
}
