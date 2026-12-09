// DKNoteTopBarGlass.m — 顶栏玻璃引擎：圆钮与中部胶囊的几何、元素对位、态切换配对，以及所做改动的记录与还原。
#import "DKNoteTopBarGlass.h"
#import "DKChatGlassStore.h"
#import "DKKeys.h"
#import "DKNoteDetailGlassShared.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

#import <objc/runtime.h>

static char kDKNoteTopBarStateKey;
static char kDKNoteTopBarResyncKey;
static NSHashTable<UIView *> *gDKNoteTopBars;

@interface DKNoteTopBarSlot ()
@property (nonatomic, weak) UIView *view;
@property (nonatomic) CGRect frame;
@property (nonatomic) CGPoint layoutCenter;
@end
@implementation DKNoteTopBarSlot
@end

@interface DKNoteTopBarGlassState : NSObject
@property (nonatomic, strong) UIVisualEffectView *container;
@property (nonatomic, copy) NSArray<DKNoteTopBarSlot *> *middle;
@property (nonatomic, strong) DKNoteTopBarSlot *primary;
@property (nonatomic, strong) NSHashTable<UIView *> *moved;
@property (nonatomic, strong) NSHashTable<UIView *> *faded;
@property (nonatomic, weak) UIView *listHeader;
@property (nonatomic) BOOL syncing;
@end
@implementation DKNoteTopBarGlassState
- (void)dealloc {
    DKAdjustFade(_listHeader, 1.0, CGSizeZero);
}
@end

static DKNoteTopBarGlassState *DKNoteTopBarStateFor(UIView *bar) {
    return bar ? objc_getAssociatedObject(bar, &kDKNoteTopBarStateKey) : nil;
}

static BOOL DKNoteShown(UIView *view) {
    return view && !view.hidden && view.alpha > 0.01;
}

static CGPoint DKNoteMid(CGRect rect) {
    return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
}

static CGRect DKNoteCapsule(CGFloat x, CGFloat width, CGFloat centerY) {
    return CGRectMake(x, centerY - kDKNoteTopHeight * 0.5, width, kDKNoteTopHeight);
}

// 部件在原生布局下的框（不含本模块的平移），顶栏坐标。
static CGRect DKNoteLayoutBox(UIView *view, UIView *bar) {
    return view ? [view.superview convertRect:DKAdjustLayoutFrame(view) toView:bar] : CGRectNull;
}

// 部件内容区域在原生布局下的位置，顶栏坐标。
static CGRect DKNoteLayoutContent(DKNoteTopBarElement *element, UIView *bar) {
    UIView *view = element.view;
    if (!view) return CGRectNull;
    CGRect frame = DKAdjustLayoutFrame(view);
    CGRect content = CGRectOffset(element.content, CGRectGetMinX(frame) - CGRectGetMinX(view.bounds),
                                  CGRectGetMinY(frame) - CGRectGetMinY(view.bounds));
    return [view.superview convertRect:content toView:bar];
}

// 首次接管的视图直接落到目标态，不随本轮动画从原生位置滑入或淡出。
static void DKNoteAdjust(UIView *view, NSHashTable<UIView *> *previous, void (^adjust)(void)) {
    if ([previous containsObject:view]) adjust();
    else [UIView performWithoutAnimation:adjust];
}

// 平移部件及其伴随视图，使内容中心落到顶栏坐标 target。
static void DKNoteMoveElement(DKNoteTopBarElement *element, CGPoint target, UIView *bar, NSHashTable<UIView *> *previous,
                              NSHashTable<UIView *> *moved) {
    CGRect content = DKNoteLayoutContent(element, bar);
    if (CGRectIsNull(content)) return;
    CGPoint source = DKNoteMid(content);
    NSArray<UIView *> *views = [@[element.view] arrayByAddingObjectsFromArray:element.companions ?: @[]];
    for (UIView *view in views) {
        CGPoint from = [view.superview convertPoint:source fromView:bar];
        CGPoint to = [view.superview convertPoint:target fromView:bar];
        DKNoteAdjust(view, previous, ^{
            DKAdjustTransform(view, CGAffineTransformMakeTranslation(to.x - from.x, to.y - from.y));
        });
        [moved addObject:view];
    }
}

static DKNoteTopBarSlot *DKNoteMakeSlot(DKNoteTopBarElement *element, CGRect frame, UIView *bar) {
    DKNoteTopBarSlot *slot = [DKNoteTopBarSlot new];
    slot.view = element.view;
    slot.frame = frame;
    slot.layoutCenter = DKNoteMid(DKNoteLayoutBox(element.view, bar));
    return slot;
}

// 作者态自左向右为头像、昵称、关注；关注保持原生横向位置，昵称胶囊在关注之前收窄，放不下时截断。
static NSArray<DKNoteTopBarSlot *> *DKNoteLayoutAuthor(UIView *bar, DKNoteTopBarParts *parts, CGFloat centerY,
                                                       CGFloat cursor, CGFloat limit, NSHashTable<UIView *> *previous,
                                                       NSHashTable<UIView *> *moved, DKNoteTopBarSlot **nameSlot,
                                                       BOOL *maskName) {
    NSMutableArray<DKNoteTopBarSlot *> *slots = [NSMutableArray arrayWithCapacity:3];
    DKNoteTopBarElement *avatar = parts.avatar;
    if (avatar.view && !avatar.view.hidden) {
        CGRect frame = DKNoteCapsule(cursor, kDKNoteTopHeight, centerY);
        DKNoteMoveElement(avatar, DKNoteMid(frame), bar, previous, moved);
        [slots addObject:DKNoteMakeSlot(avatar, frame, bar)];
        cursor = CGRectGetMaxX(frame) + kDKNoteClusterGap;
    }

    DKNoteTopBarElement *follow = parts.follow;
    CGRect followBox = DKNoteLayoutBox(follow.view, bar);
    DKNoteTopBarSlot *followSlot = nil;
    if (DKNoteShown(follow.view) && !CGRectIsEmpty(followBox)) {
        CGRect frame = DKNoteCapsule(CGRectGetMinX(followBox), CGRectGetWidth(followBox), centerY);
        DKNoteMoveElement(follow, DKNoteMid(frame), bar, previous, moved);
        followSlot = DKNoteMakeSlot(follow, frame, bar);
        limit = MIN(limit, CGRectGetMinX(frame) - kDKNoteEdge);
    }

    DKNoteTopBarElement *name = parts.name;
    CGRect content = DKNoteLayoutContent(name, bar);
    CGFloat textWidth = CGRectIsNull(content) ? 0.0 : CGRectGetWidth(content);
    CGFloat wantedWidth = textWidth + 2.0 * kDKNoteNamePadding;
    CGFloat width = MIN(wantedWidth, limit - cursor);
    if (textWidth > 0.0 && width > 0.0 && !name.view.hidden) {
        CGRect frame = DKNoteCapsule(cursor, width, centerY);
        DKNoteMoveElement(name, CGPointMake(cursor + kDKNoteNamePadding + textWidth * 0.5, centerY), bar, previous, moved);
        *nameSlot = DKNoteMakeSlot(name, frame, bar);
        [slots addObject:*nameSlot];
        *maskName = width < wantedWidth;
    }
    if (followSlot) [slots addObject:followSlot];
    return slots;
}

static DKNoteTopBarSlot *DKNoteLayoutTitle(UIView *bar, DKNoteTopBarElement *title, CGFloat centerY,
                                           NSHashTable<UIView *> *previous, NSHashTable<UIView *> *moved) {
    CGRect content = DKNoteLayoutContent(title, bar);
    if (CGRectIsNull(content) || CGRectGetWidth(content) <= 0.0 || title.view.hidden) return nil;
    CGFloat width = CGRectGetWidth(content) + 2.0 * kDKNoteNamePadding;
    CGRect frame = DKNoteCapsule(CGRectGetMidX(content) - width * 0.5, width, centerY);
    DKNoteMoveElement(title, DKNoteMid(frame), bar, previous, moved);
    return DKNoteMakeSlot(title, frame, bar);
}

// 分页标签不移动，胶囊以文字为中心、两侧各留一份文字内边距；相邻文字之间的空隙对半分给两侧胶囊并扣去一份簇间距，
// 两端不越过 minX 与 maxX。
static NSArray<DKNoteTopBarSlot *> *DKNoteLayoutSegments(UIView *bar, NSArray<DKNoteTopBarElement *> *segments,
                                                         CGFloat centerY, CGFloat minX, CGFloat maxX) {
    NSMutableArray<DKNoteTopBarElement *> *shown = [NSMutableArray arrayWithCapacity:segments.count];
    NSMapTable<DKNoteTopBarElement *, NSValue *> *contents = [NSMapTable strongToStrongObjectsMapTable];
    for (DKNoteTopBarElement *segment in segments) {
        CGRect content = DKNoteLayoutContent(segment, bar);
        if (CGRectIsNull(content) || CGRectGetWidth(content) <= 0.0) continue;
        [shown addObject:segment];
        [contents setObject:[NSValue valueWithCGRect:content] forKey:segment];
    }
    [shown sortUsingComparator:^NSComparisonResult(DKNoteTopBarElement *lhs, DKNoteTopBarElement *rhs) {
        CGFloat a = CGRectGetMidX([contents objectForKey:lhs].CGRectValue);
        CGFloat b = CGRectGetMidX([contents objectForKey:rhs].CGRectValue);
        return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
    }];

    NSMutableArray<DKNoteTopBarSlot *> *slots = [NSMutableArray arrayWithCapacity:shown.count];
    for (NSUInteger i = 0; i < shown.count; i++) {
        CGRect content = [contents objectForKey:shown[i]].CGRectValue;
        CGFloat left = CGRectGetMinX(content) - minX;
        CGFloat right = maxX - CGRectGetMaxX(content);
        if (i > 0) {
            CGRect previous = [contents objectForKey:shown[i - 1]].CGRectValue;
            left = (CGRectGetMinX(content) - CGRectGetMaxX(previous) - kDKNoteClusterGap) * 0.5;
        }
        if (i + 1 < shown.count) {
            CGRect next = [contents objectForKey:shown[i + 1]].CGRectValue;
            right = (CGRectGetMinX(next) - CGRectGetMaxX(content) - kDKNoteClusterGap) * 0.5;
        }
        CGFloat halfWidth = CGRectGetWidth(content) * 0.5 + MIN(kDKNoteNamePadding, MIN(left, right));
        if (halfWidth <= 0.0) continue;
        CGFloat centerX = CGRectGetMidX(content);
        [slots addObject:DKNoteMakeSlot(shown[i], DKNoteCapsule(centerX - halfWidth, 2.0 * halfWidth, centerY), bar)];
    }
    return slots;
}

static DKNoteTopBarSlot *DKNoteNearestSlot(DKNoteTopBarSlot *slot, NSArray<DKNoteTopBarSlot *> *slots) {
    DKNoteTopBarSlot *nearest = nil;
    CGFloat best = CGFLOAT_MAX;
    for (DKNoteTopBarSlot *candidate in slots) {
        if (candidate == slot) continue;
        CGFloat dx = CGRectGetMidX(candidate.frame) - CGRectGetMidX(slot.frame);
        CGFloat dy = CGRectGetMidY(candidate.frame) - CGRectGetMidY(slot.frame);
        CGFloat distance = dx * dx + dy * dy;
        if (distance >= best) continue;
        nearest = candidate;
        best = distance;
    }
    return nearest;
}

// 新旧中部槽位以主玻璃对齐：相同相对下标的槽位交接同一块玻璃形变，其余就近退场或入场。
API_AVAILABLE(ios(26.0))
static void DKNotePairGlass(DKChatGlassStore *store, UIView *carrier, DKNoteTopBarGlassState *state,
                            NSArray<DKNoteTopBarSlot *> *middle, DKNoteTopBarSlot *primary,
                            NSArray<DKNoteTopBarSlot *> *layout) {
    NSArray<DKNoteTopBarSlot *> *old = state.middle;
    NSMutableArray<DKNoteTopBarSlot *> *exits = [old mutableCopy];
    NSMutableArray<DKNoteTopBarSlot *> *entries = [middle mutableCopy];
    if (state.primary && primary) {
        NSInteger from = [old indexOfObjectIdenticalTo:state.primary];
        NSInteger to = [middle indexOfObjectIdenticalTo:primary];
        NSInteger last = MIN((NSInteger)old.count - from, (NSInteger)middle.count - to);
        for (NSInteger offset = -MIN(from, to); offset < last; offset++) {
            DKNoteTopBarSlot *outgoing = old[from + offset];
            DKNoteTopBarSlot *incoming = middle[to + offset];
            if ([store moveSlotFromSource:outgoing.view toSource:incoming.view]) {
                [exits removeObjectIdenticalTo:outgoing];
                [entries removeObjectIdenticalTo:incoming];
            }
        }
    }
    for (DKNoteTopBarSlot *slot in exits) {
        DKNoteTopBarSlot *nearest = DKNoteNearestSlot(slot, layout);
        if (nearest) [store retireGlassFor:slot.view toFrame:nearest.frame];
    }
    for (DKNoteTopBarSlot *slot in entries) {
        DKNoteTopBarSlot *nearest = DKNoteNearestSlot(slot, layout);
        if (nearest) [store prepareGlassFor:slot.view in:carrier fromFrame:nearest.frame];
    }
}

// 玻璃统一挂在栏最底层的容器里，静止时按合并间距保持独立，形变时相互融合。
API_AVAILABLE(ios(26.0))
static UIView *DKNoteGlassCarrier(UIView *bar, DKNoteTopBarGlassState *state) {
    UIVisualEffectView *container = state.container;
    if (!container) {
        [UIView performWithoutAnimation:^{
            UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithFrame:bar.bounds];
            view.userInteractionEnabled = NO;
            [bar insertSubview:view atIndex:0];
            state.container = view;
        }];
        container = state.container;
    }
    container.frame = bar.bounds;
    if (!container.effect && !CGRectIsEmpty(container.bounds)) {
        UIGlassContainerEffect *effect = [UIGlassContainerEffect new];
        effect.spacing = kDKNoteGlassMergeSpacing;
        [UIView performWithoutAnimation:^{ container.effect = effect; }];
    }
    return container.contentView;
}

// 顶栏显示分页标签时，列表里吸顶的同一组分页标签淡出。
static void DKNoteSyncListHeader(UIView *bar, DKNoteTopBarGlassState *state, BOOL segmented) {
    static Class headerClass;
    if (!headerClass) headerClass = objc_getClass("IESSegmentedControl");
    UIView *header = nil;
    if (segmented && headerClass) {
        for (UIView *child in DKNoteScrollerForBar(bar).subviews) {
            if (![child isKindOfClass:headerClass]) continue;
            header = child;
            break;
        }
    }
    if (header != state.listHeader) {
        DKAdjustFade(state.listHeader, 1.0, CGSizeZero);
        state.listHeader = header;
    }
    DKAdjustFade(header, 0.0, CGSizeZero);
}

NSArray<DKNoteTopBarSlot *> *DKNoteTopBarApply(UIView *bar, DKNoteTopBarParts *parts, BOOL animate) {
    DKNoteTopBarGlassState *state = DKNoteTopBarStateFor(bar);
    if (!state) {
        state = [DKNoteTopBarGlassState new];
        objc_setAssociatedObject(bar, &kDKNoteTopBarStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.syncing = YES;
    NSHashTable<UIView *> *moved = [NSHashTable weakObjectsHashTable];
    NSHashTable<UIView *> *faded = [NSHashTable weakObjectsHashTable];

    DKChatGlassStore *store = [DKChatGlassStore storeForOwner:bar create:YES];
    [store beginWithClear:DKPrefBool(DKKeyNoteDetailGlassClear) style:bar.traitCollection.userInterfaceStyle
       animateSlotChanges:animate];
    [store clearBackingOfView:bar];
    for (UIView *view in parts.decorations) {
        DKNoteAdjust(view, state.faded, ^{ DKAdjustFade(view, 0.0, CGSizeZero); });
        [faded addObject:view];
    }

    CGFloat centerY = CGRectGetMidY(DKNoteLayoutBox(parts.back.view, bar));
    CGRect backFrame = DKNoteCapsule(CGRectGetMinX(bar.bounds) + kDKNoteEdge, kDKNoteTopHeight, centerY);
    CGRect searchFrame = DKNoteCapsule(CGRectGetMaxX(bar.bounds) - kDKNoteEdge - kDKNoteTopHeight, kDKNoteTopHeight, centerY);
    DKNoteMoveElement(parts.back, DKNoteMid(backFrame), bar, state.moved, moved);
    DKNoteMoveElement(parts.search, DKNoteMid(searchFrame), bar, state.moved, moved);
    DKNoteTopBarSlot *back = DKNoteMakeSlot(parts.back, backFrame, bar);
    DKNoteTopBarSlot *search = DKNoteShown(parts.search.view) ? DKNoteMakeSlot(parts.search, searchFrame, bar) : nil;

    CGFloat middleMinX = CGRectGetMaxX(backFrame) + kDKNoteClusterGap;
    CGFloat middleMaxX = CGRectGetMinX(searchFrame) - kDKNoteEdge;
    DKNoteTopBarSlot *name = nil;
    BOOL maskName = NO;
    NSArray<DKNoteTopBarSlot *> *author = DKNoteLayoutAuthor(bar, parts, centerY, middleMinX, middleMaxX, state.moved, moved,
                                                             &name, &maskName);
    DKNoteTopBarSlot *title = DKNoteLayoutTitle(bar, parts.title, centerY, state.moved, moved);

    NSArray<DKNoteTopBarSlot *> *middle = @[];
    DKNoteTopBarSlot *primary = nil;
    switch (parts.state) {
        case DKNoteTopBarStateAuthor:
            middle = author;
            primary = name;
            break;
        case DKNoteTopBarStateTitle:
            middle = title ? @[title] : @[];
            primary = title;
            break;
        case DKNoteTopBarStateSegmented:
            middle = DKNoteLayoutSegments(bar, parts.segments, centerY, middleMinX, middleMaxX);
            primary = middle.firstObject;
            break;
        case DKNoteTopBarStateEmpty:
            break;
    }

    NSMutableArray<DKNoteTopBarSlot *> *layout = [NSMutableArray arrayWithObject:back];
    [layout addObjectsFromArray:middle];
    if (search) [layout addObject:search];
    UIView *carrier = DKNoteGlassCarrier(bar, state);
    if (animate) DKNotePairGlass(store, carrier, state, middle, primary, layout);
    BOOL authorState = parts.state == DKNoteTopBarStateAuthor;
    NSMutableArray<DKNoteTopBarSlot *> *tappable = [NSMutableArray arrayWithCapacity:layout.count];
    for (DKNoteTopBarSlot *slot in layout) {
        UIVisualEffectView *glass = [store placeGlassFor:slot.view in:carrier frame:slot.frame shape:DKChatGlassShapeRounded
                                                  radius:kDKNoteTopHeight * 0.5 interactive:NO tint:nil];
        if (!glass) continue;
        if (authorState || slot == back || slot == search) [tappable addObject:slot];
        if (authorState && maskName && slot == primary) [store maskView:slot.view toGlass:glass];
    }
    state.middle = middle;
    state.primary = primary;
    DKNoteSetContentOverflow(bar, YES);
    [store end];
    BOOL segmented = parts.state == DKNoteTopBarStateSegmented;
    DKNoteSyncListHeader(bar, state, segmented);
    // 列表吸顶后正文钉在顶栏下，淡出正文并让列表透到顶栏下。
    DKNoteSetSegmentedOverflow(bar, segmented || parts.listPinned);

    // 退场中的部件保持上一轮的调整，其余上一轮改过、本轮不再涉及的视图复位。
    for (UIView *view in parts.retained) {
        if ([state.moved containsObject:view]) [moved addObject:view];
        if ([state.faded containsObject:view]) [faded addObject:view];
    }
    for (UIView *view in state.moved.allObjects) {
        if (![moved containsObject:view]) DKAdjustTransform(view, CGAffineTransformIdentity);
    }
    for (UIView *view in state.faded.allObjects) {
        if (![faded containsObject:view]) DKAdjustFade(view, 1.0, CGSizeZero);
    }
    state.moved = moved;
    state.faded = faded;
    state.syncing = NO;
    return tappable;
}

void DKNoteTopBarRestore(UIView *bar) {
    DKNoteTopBarGlassState *state = DKNoteTopBarStateFor(bar);
    if (!state) return;
    [UIView performWithoutAnimation:^{
        state.syncing = YES;
        if (@available(iOS 26.0, *)) [DKChatGlassStore removeStoreForOwner:bar];
        [state.container removeFromSuperview];
        for (UIView *view in state.moved.allObjects) DKAdjustTransform(view, CGAffineTransformIdentity);
        for (UIView *view in state.faded.allObjects) DKAdjustFade(view, 1.0, CGSizeZero);
        DKNoteSyncListHeader(bar, state, NO);
        DKNoteSetSegmentedOverflow(bar, NO);
        DKNoteSetContentOverflow(bar, NO);
        objc_setAssociatedObject(bar, &kDKNoteTopBarStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }];
}

BOOL DKNoteTopBarSyncing(UIView *bar) {
    return DKNoteTopBarStateFor(bar).syncing;
}

void DKNoteTopBarTrack(UIView *bar, void (^resync)(UIView *bar)) {
    if (!bar || objc_getAssociatedObject(bar, &kDKNoteTopBarResyncKey)) return;
    if (!gDKNoteTopBars) gDKNoteTopBars = [NSHashTable weakObjectsHashTable];
    objc_setAssociatedObject(bar, &kDKNoteTopBarResyncKey, resync, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [gDKNoteTopBars addObject:bar];
}

BOOL DKNoteTopBarTracked(UIView *view) {
    return view && objc_getAssociatedObject(view, &kDKNoteTopBarResyncKey) != nil;
}

void DKNoteTopBarResync(UIView *bar) {
    void (^resync)(UIView *) = bar ? objc_getAssociatedObject(bar, &kDKNoteTopBarResyncKey) : nil;
    if (resync) resync(bar);
}

void DKNoteRefreshTopBars(void) {
    for (UIView *bar in gDKNoteTopBars.allObjects) DKNoteTopBarResync(bar);
}
