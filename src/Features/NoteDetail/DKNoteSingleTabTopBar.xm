// DKNoteSingleTabTopBar.xm — 单分页图文详情页滚过正文后把顶栏标为列表吸顶；有标题态的原生顶栏另切到标题态显示该分页名称。
#import "DKGlassGuard.h"
#import "DKNoteDetailGlassShared.h"
#import "DKNoteTopBarGlass.h"

#import <objc/runtime.h>

@interface DKNoteTabListController : UIViewController
- (BOOL)enableSegmentedControlForTabList;
@end

@interface DKNoteTabListGeometry : NSObject
@property (nonatomic, readonly) CGFloat headerViewHeight;
@end

@interface DKNoteTabControl : UIView
- (UICollectionViewCell *)cellAtIndex:(NSInteger)index;
@end

@interface DKNoteTabCell : UICollectionViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@end

@interface DKNoteStatefulTopBar : UIView
- (DKNoteTabControl *)segmentedControl;
- (void)animatedChange:(NSInteger)type;
@end

// 原生顶栏中部状态：作者态、标题态。
static const NSInteger kDKNoteTopBarAuthor = 0;
static const NSInteger kDKNoteTopBarTitle = 1;
static const CGFloat kDKNoteStickTolerance = 0.5;

static Class gDKNoteSingleTabHolderClass;
static Class gDKNoteSingleTabTitleBarClass;
static Class gDKNoteSingleTabControlClass;
static Class gDKNoteSingleTabCellClass;
static char kDKNoteSingleTabKey;

@interface DKNoteSingleTabState : NSObject
@property (nonatomic, weak) UILabel *title;
@property (nonatomic, copy) NSString *nativeText;
@property (nonatomic, copy) NSString *appliedText;
@property (nonatomic) BOOL collapsed;
@end
@implementation DKNoteSingleTabState
@end

// 顶栏与外层滚动视图同级，或位于滚动视图父视图的同级。
static UIView *DKNoteBarForScroller(UIScrollView *scroller) {
    UIView *node = scroller;
    for (NSInteger level = 0; level < 2 && node.superview; level++, node = node.superview) {
        for (UIView *sibling in node.superview.subviews) {
            if (DKNoteTopBarTracked(sibling)) return sibling;
        }
    }
    return nil;
}

static BOOL DKNoteSingleTabTitled(UIView *bar) {
    return gDKNoteSingleTabTitleBarClass && [bar isKindOfClass:gDKNoteSingleTabTitleBarClass];
}

// 单分页时原生顶栏的分页控件不显示，但仍持有唯一分页的实时标题（含计数）。
static NSString *DKNoteSingleTabTitle(DKNoteStatefulTopBar *bar) {
    DKNoteTabControl *control = bar.segmentedControl;
    if (![control isKindOfClass:gDKNoteSingleTabControlClass]) return nil;
    DKNoteTabCell *cell = (DKNoteTabCell *)[control cellAtIndex:0];
    return [cell isKindOfClass:gDKNoteSingleTabCellClass] ? cell.titleLabel.text : nil;
}

// 标题态标签换成唯一分页的实时标题；标签或标题缺失时返回 NO，不切态。
static BOOL DKNoteApplySingleTabTitle(DKNoteStatefulTopBar *bar, DKNoteSingleTabState *state) {
    UILabel *title = DKNoteNativeTitleLabel(bar);
    NSString *text = DKNoteSingleTabTitle(bar);
    if (!title || text.length == 0) return NO;
    if (state.title != title || ![title.text isEqualToString:state.appliedText]) {
        state.title = title;
        state.nativeText = title.text;
    }
    state.appliedText = text;
    title.text = text;
    // 切态前排定标签，玻璃按最终宽度形变。
    [title.superview layoutIfNeeded];
    return YES;
}

// 有标题态的顶栏切态，由切态回调同步玻璃；其余顶栏保持当前态，按吸顶重新同步。
static void DKNoteSetSingleTabCollapsed(UIView *bar, BOOL collapsed) {
    DKNoteSingleTabState *state = objc_getAssociatedObject(bar, &kDKNoteSingleTabKey);
    if (state.collapsed == collapsed) return;
    if (!state) {
        state = [DKNoteSingleTabState new];
        objc_setAssociatedObject(bar, &kDKNoteSingleTabKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL titled = DKNoteSingleTabTitled(bar);
    if (titled && collapsed && !DKNoteApplySingleTabTitle((DKNoteStatefulTopBar *)bar, state)) return;
    state.collapsed = collapsed;
    if (titled) [(DKNoteStatefulTopBar *)bar animatedChange:collapsed ? kDKNoteTopBarTitle : kDKNoteTopBarAuthor];
    else DKNoteTopBarResync(bar);
}

BOOL DKNoteSingleTabCollapsed(UIView *bar) {
    return ((DKNoteSingleTabState *)objc_getAssociatedObject(bar, &kDKNoteSingleTabKey)).collapsed;
}

void DKNoteResetSingleTab(UIView *bar) {
    DKNoteSingleTabState *state = objc_getAssociatedObject(bar, &kDKNoteSingleTabKey);
    if (!state) return;
    objc_setAssociatedObject(bar, &kDKNoteSingleTabKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (state.collapsed && DKNoteSingleTabTitled(bar)) [(DKNoteStatefulTopBar *)bar animatedChange:kDKNoteTopBarAuthor];
    UILabel *title = state.title;
    if ([title.text isEqualToString:state.appliedText]) title.text = state.nativeText;
}

%group DKNoteSingleTabHooks
%hook DKNoteTabListController
- (void)tabListContainerScrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;
    if (!NSThread.isMainThread || !DKNoteGlassEnabled() || [self enableSegmentedControlForTabList]) return;
    DKNoteTabListGeometry *holder = (DKNoteTabListGeometry *)scrollView.delegate;
    if (![holder isKindOfClass:gDKNoteSingleTabHolderClass]) return;
    UIView *bar = DKNoteBarForScroller(scrollView);
    // 与多分页吸顶同一时刻：正文整体滚出，分页列表顶边抵达顶栏底边。
    if (bar) DKNoteSetSingleTabCollapsed(bar, scrollView.contentOffset.y >= holder.headerViewHeight - kDKNoteStickTolerance);
}
%end
%end

void DKNoteEnableSingleTabTitle(Class barClass) {
    Class control = objc_getClass("IESSegmentedControl");
    Class cell = objc_getClass("IESSegmentedItemCell");
    if (!class_getInstanceMethod(barClass, @selector(segmentedControl))
        || !class_getInstanceMethod(barClass, @selector(animatedChange:))
        || !class_getInstanceMethod(control, @selector(cellAtIndex:))
        || !class_getInstanceMethod(cell, @selector(titleLabel))) return;
    gDKNoteSingleTabTitleBarClass = barClass;
    gDKNoteSingleTabControlClass = control;
    gDKNoteSingleTabCellClass = cell;
}

%ctor {
    if (!DKGlassOSAvailable()) return;
    Class controller = objc_getClass("AWEKnowledgeRichContentImpl.FullPageFeedTabListViewController");
    Class holder = objc_getClass("AWETabListInnerViewHolder");
    if (!class_getInstanceMethod(controller, @selector(tabListContainerScrollViewDidScroll:))
        || !class_getInstanceMethod(controller, @selector(enableSegmentedControlForTabList))
        || !class_getInstanceMethod(holder, @selector(headerViewHeight))) return;
    gDKNoteSingleTabHolderClass = holder;
    %init(DKNoteSingleTabHooks, DKNoteTabListController=controller);
}
