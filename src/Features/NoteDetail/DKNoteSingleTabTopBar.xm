// DKNoteSingleTabTopBar.xm — 单分页图文详情页滚过正文后，原生顶栏切到标题态并显示该分页名称，由顶栏玻璃居中成胶囊。
#import "DKNoteDetailGlassShared.h"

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

static Class gDKNoteSingleTabBarClass;
static Class gDKNoteSingleTabHolderClass;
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
static DKNoteStatefulTopBar *DKNoteBarForScroller(UIScrollView *scroller) {
    UIView *node = scroller;
    for (NSInteger level = 0; level < 2 && node.superview; level++, node = node.superview) {
        for (UIView *sibling in node.superview.subviews) {
            if ([sibling isKindOfClass:gDKNoteSingleTabBarClass]) return (DKNoteStatefulTopBar *)sibling;
        }
    }
    return nil;
}

// 单分页时原生顶栏的分页控件不显示，但仍持有唯一分页的实时标题（含计数）。
static NSString *DKNoteSingleTabTitle(DKNoteStatefulTopBar *bar) {
    DKNoteTabControl *control = bar.segmentedControl;
    if (![control isKindOfClass:gDKNoteSingleTabControlClass]) return nil;
    DKNoteTabCell *cell = (DKNoteTabCell *)[control cellAtIndex:0];
    return [cell isKindOfClass:gDKNoteSingleTabCellClass] ? cell.titleLabel.text : nil;
}

static void DKNoteSetSingleTabCollapsed(DKNoteStatefulTopBar *bar, BOOL collapsed) {
    DKNoteSingleTabState *state = objc_getAssociatedObject(bar, &kDKNoteSingleTabKey);
    if (state.collapsed == collapsed) return;
    if (collapsed) {
        UILabel *title = DKNoteNativeTitleLabel(bar);
        NSString *text = DKNoteSingleTabTitle(bar);
        if (!title || text.length == 0) return;
        if (!state) {
            state = [DKNoteSingleTabState new];
            objc_setAssociatedObject(bar, &kDKNoteSingleTabKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (state.title != title || ![title.text isEqualToString:state.appliedText]) {
            state.title = title;
            state.nativeText = title.text;
        }
        state.appliedText = text;
        title.text = text;
        // 切态前排定标签，玻璃按最终宽度形变。
        [title.superview layoutIfNeeded];
    }
    state.collapsed = collapsed;
    [bar animatedChange:collapsed ? kDKNoteTopBarTitle : kDKNoteTopBarAuthor];
}

BOOL DKNoteSingleTabCollapsed(UIView *bar) {
    return ((DKNoteSingleTabState *)objc_getAssociatedObject(bar, &kDKNoteSingleTabKey)).collapsed;
}

void DKNoteResetSingleTab(UIView *bar) {
    DKNoteSingleTabState *state = objc_getAssociatedObject(bar, &kDKNoteSingleTabKey);
    if (!state) return;
    objc_setAssociatedObject(bar, &kDKNoteSingleTabKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (state.collapsed) [(DKNoteStatefulTopBar *)bar animatedChange:kDKNoteTopBarAuthor];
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
    DKNoteStatefulTopBar *bar = DKNoteBarForScroller(scrollView);
    // 与多分页吸顶同一时刻：正文整体滚出，分页列表顶边抵达顶栏底边。
    if (bar) DKNoteSetSingleTabCollapsed(bar, scrollView.contentOffset.y >= holder.headerViewHeight - kDKNoteStickTolerance);
}
%end
%end

void DKNoteInstallSingleTabHooks(Class barClass) {
    Class controller = objc_getClass("AWEKnowledgeRichContentImpl.FullPageFeedTabListViewController");
    Class holder = objc_getClass("AWETabListInnerViewHolder");
    Class control = objc_getClass("IESSegmentedControl");
    Class cell = objc_getClass("IESSegmentedItemCell");
    if (!class_getInstanceMethod(controller, @selector(tabListContainerScrollViewDidScroll:))
        || !class_getInstanceMethod(controller, @selector(enableSegmentedControlForTabList))
        || !class_getInstanceMethod(holder, @selector(headerViewHeight))
        || !class_getInstanceMethod(barClass, @selector(segmentedControl))
        || !class_getInstanceMethod(barClass, @selector(animatedChange:))
        || !class_getInstanceMethod(control, @selector(cellAtIndex:))
        || !class_getInstanceMethod(cell, @selector(titleLabel))) return;
    gDKNoteSingleTabBarClass = barClass;
    gDKNoteSingleTabHolderClass = holder;
    gDKNoteSingleTabControlClass = control;
    gDKNoteSingleTabCellClass = cell;
    %init(DKNoteSingleTabHooks, DKNoteTabListController=controller);
}
