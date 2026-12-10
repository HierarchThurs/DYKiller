// DKSettingsListDrag.xm — 可排序列表的拖动排序：系统拖放代理、预览轮廓，以及浮起、落位与取消动画的收尾时机。

#import "DKSettingsListInternal.h"

@interface _UITableViewDragController : NSObject
@end

@interface _UITableViewDropController : NSObject
@end

// 进行中的拖动排序：所在表格与分区、被拖动的行，以及尚未结束的落位或取消动画数。
static BOOL gDKDragActive;
static NSUInteger gDKDragGeneration;
static __weak UITableView *gDKDragTable;
static NSInteger gDKDragSection = NSNotFound;
static __weak AWESettingItemModel *gDKDragItem;
static NSInteger gDKDragPendingAnimations;
static BOOL gDKDragPassScheduled;

BOOL DKListDragActive(void) {
    return gDKDragActive;
}

NSUInteger DKListDragGeneration(void) {
    return gDKDragGeneration;
}

AWESettingItemModel *DKListDragItem(void) {
    return gDKDragItem;
}

BOOL DKListDragging(UITableView *table, NSInteger section) {
    return gDKDragActive && table && gDKDragTable == table && gDKDragSection == section;
}

// 表格在本轮回调返回后才挪动各行，下一轮再按挪动后的排布成形；同一轮内多次请求只算一次。
void DKListScheduleDragPass(void) {
    if (gDKDragPassScheduled) return;
    gDKDragPassScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gDKDragPassScheduled = NO;
        UITableView *table = gDKDragTable;
        if (gDKDragActive && table) DKListLayoutDrag(table, gDKDragSection);
    });
}

static void DKListDragEnd(void) {
    if (!gDKDragActive) return;
    UITableView *table = gDKDragTable;
    NSInteger section = gDKDragSection;
    gDKDragActive = NO;
    gDKDragTable = nil;
    gDKDragSection = NSNotFound;
    gDKDragItem = nil;
    gDKDragPendingAnimations = 0;
    if (!table || section == NSNotFound || section >= table.numberOfSections) return;
    DKListSyncSectionCorners(table, (NSUInteger)section, (NSUInteger)[table numberOfRowsInSection:section]);
}

static void DKListDragBegin(UITableView *table, NSInteger section, AWESettingItemModel *item) {
    DKListDragEnd();
    gDKDragActive = YES;
    gDKDragGeneration++;
    gDKDragTable = table;
    gDKDragSection = section;
    gDKDragItem = item;
    DKListLayoutDrag(table, section);
}

// 落位或取消动画结束后卡片再合拢，合拢与拖动中的分离共用同一形变。
static void DKListDragAwait(UIView *view, id<UIDragAnimating> animator) {
    if (!gDKDragActive || view != gDKDragTable || !animator) return;
    NSUInteger generation = gDKDragGeneration;
    gDKDragPendingAnimations++;
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        if (!gDKDragActive || gDKDragGeneration != generation) return;
        if (--gDKDragPendingAnimations <= 0) DKListDragEnd();
    }];
}

#pragma mark - 拖动预览

static AWESettingsTableViewCell *DKListPreviewCell(UITableView *tableView, NSIndexPath *indexPath, UIView **card) {
    AWESettingsTableViewCell *cell = (AWESettingsTableViewCell *)[tableView cellForRowAtIndexPath:indexPath];
    UIView *container = [cell respondsToSelector:@selector(containerView)] ? cell.containerView : nil;
    for (UITableViewCell *visible in tableView.visibleCells) {
        if (container) break;
        if (![visible respondsToSelector:@selector(containerView)]) continue;
        cell = (AWESettingsTableViewCell *)visible;
        container = cell.containerView;
    }
    if (card) *card = container;
    return container ? cell : nil;
}

// 浮起：叠一层轻微高亮的独立卡片。
static UIDragPreviewParameters *DKListLiftParameters(UITableView *tableView, NSIndexPath *indexPath) {
    UIView *card = nil;
    AWESettingsTableViewCell *cell = DKListPreviewCell(tableView, indexPath, &card);
    if (!cell) return nil;
    UITraitCollection *traits = card.traitCollection;
    UIColor *highlight = [[UIColor.labelColor resolvedColorWithTraitCollection:traits] colorWithAlphaComponent:0.06];
    UIDragPreviewParameters *parameters = [[UIDragPreviewParameters alloc] init];
    parameters.backgroundColor = DKListComposite(@[ highlight, DKListOpaqueCardColor(card) ], traits);
    parameters.visiblePath = DKListIsolatedPath(tableView, indexPath, cell, card);
    return parameters;
}

// 落位：收拢成落点处独立卡片的形状与底色，落定后与该行遮罩衔接，再随相邻卡片一起合拢。
static UIDragPreviewParameters *DKListDropParameters(UITableView *tableView, NSIndexPath *indexPath) {
    UIView *card = nil;
    AWESettingsTableViewCell *cell = DKListPreviewCell(tableView, indexPath, &card);
    if (!cell) return nil;
    UIDragPreviewParameters *parameters = [[UIDragPreviewParameters alloc] init];
    parameters.backgroundColor = DKListOpaqueCardColor(card);
    parameters.visiblePath = DKListIsolatedPath(tableView, indexPath, cell, card);
    return parameters;
}

BOOL DKSettingsListAllowsHighlight(UITableView *tableView, NSIndexPath *indexPath) {
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    UIGestureRecognizer *pan = tableView.panGestureRecognizer;
    if (!cell || pan.numberOfTouches == 0) return YES;
    return !DKListPointOnHandle(cell, [pan locationInView:cell]);
}

// 拖动排序走系统拖放：只在拖动柄上按住才起拖，落点限定在本列表的逐值行之间；松手后原地保序。
@interface DKSettingsListDragDelegate : NSObject <UITableViewDragDelegate, UITableViewDropDelegate>
@end

@implementation DKSettingsListDragDelegate

+ (instancetype)shared {
    static DKSettingsListDragDelegate *delegate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ delegate = [self new]; });
    return delegate;
}

- (NSArray<UIDragItem *> *)tableView:(UITableView *)tableView itemsForBeginningDragSession:(id<UIDragSession>)session
                          atIndexPath:(NSIndexPath *)indexPath {
    AWESettingItemModel *item = DKListItemAt(DKSettingsCurrentPage(), indexPath);
    DKSettingsList *list = DKListOfRow(item);
    NSArray *items = DKListSectionItems(DKSettingsCurrentPage(), indexPath.section);
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (!list || DKListRowRange(items, list).length < 2 || !DKListPointOnHandle(cell, [session locationInView:cell])) return @[];
    UIDragItem *drag = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] init]];
    drag.localObject = item;
    return @[ drag ];
}

- (UIDragPreviewParameters *)tableView:(UITableView *)tableView dragPreviewParametersForRowAtIndexPath:(NSIndexPath *)indexPath {
    return DKListLiftParameters(tableView, indexPath);
}

- (UIDragPreviewParameters *)tableView:(UITableView *)tableView dropPreviewParametersForRowAtIndexPath:(NSIndexPath *)indexPath {
    return DKListDropParameters(tableView, indexPath);
}

- (BOOL)tableView:(UITableView *)tableView dragSessionIsRestrictedToDraggingApplication:(id<UIDragSession>)session {
    return YES;
}

// 落位与取消动画开始时会话即结束：有动画在途时等动画结束再合拢，否则下一轮直接合拢。
- (void)tableView:(UITableView *)tableView dragSessionDidEnd:(id<UIDragSession>)session {
    NSUInteger generation = gDKDragGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gDKDragGeneration == generation && gDKDragPendingAnimations <= 0) DKListDragEnd();
    });
}

- (BOOL)tableView:(UITableView *)tableView canHandleDropSession:(id<UIDropSession>)session {
    return session.localDragSession != nil;
}

- (UITableViewDropProposal *)tableView:(UITableView *)tableView dropSessionDidUpdate:(id<UIDropSession>)session
                      withDestinationIndexPath:(NSIndexPath *)destinationIndexPath {
    AWESettingItemModel *item = session.localDragSession.items.firstObject.localObject;
    DKSettingsList *list = DKListOfRow(item);
    UIViewController *page = DKSettingsCurrentPage();
    NSIndexPath *source = DKListIndexPathOfItem(page, item);
    NSRange range = source ? DKListRowRange(DKListSectionItems(page, source.section), list) : NSMakeRange(NSNotFound, 0);
    BOOL inside = list && destinationIndexPath && destinationIndexPath.section == source.section
        && NSLocationInRange((NSUInteger)destinationIndexPath.row, range);
    if (source && DKListDragging(tableView, source.section)) DKListScheduleDragPass();
    return [[UITableViewDropProposal alloc] initWithDropOperation:inside ? UIDropOperationMove : UIDropOperationForbidden
                                                          intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}

- (void)tableView:(UITableView *)tableView performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
}

@end

BOOL DKListOwnsTable(UITableView *table) {
    return table && table.dragDelegate == [DKSettingsListDragDelegate shared];
}

void DKSettingsListAttach(UIViewController *page) {
    UITableView *table = DKSettingsPageTableView(page);
    if (!table) return;
    BOOL hasList = NO;
    for (AWESettingSectionModel *section in DKSettingsPageSections(page)) {
        for (AWESettingItemModel *item in section.itemArray) {
            if (DKListIndex(item)) { hasList = YES; break; }
        }
        if (hasList) break;
    }
    if (!hasList) return;
    DKSettingsListDragDelegate *delegate = [DKSettingsListDragDelegate shared];
    table.dragDelegate = delegate;
    table.dropDelegate = delegate;
    table.dragInteractionEnabled = YES;
}

%group DKListLiftHooks
%hook _UITableViewDragController

// 浮起即开始拖动排布：被拖动的卡片独立成形，相邻卡片随浮起分离。
// 浮起完成即进入拖动会话；未起拖就松手时浮起动画收回、不会再有会话回调，收回后在此合拢。
- (void)dragInteraction:(UIDragInteraction *)interaction willAnimateLiftWithAnimator:(id<UIDragAnimating>)animator
                session:(id<UIDragSession>)session {
    %orig;
    UITableView *table = (UITableView *)interaction.view;
    AWESettingItemModel *item = session.items.firstObject.localObject;
    if (![table isKindOfClass:UITableView.class] || !DKListOwnsTable(table)
        || ![item isKindOfClass:NSClassFromString(@"AWESettingItemModel")] || !DKListOfRow(item)) return;
    NSIndexPath *path = DKListIndexPathOfItem(DKSettingsCurrentPage(), item);
    if (!path) return;
    DKListDragBegin(table, path.section, item);
    NSUInteger generation = gDKDragGeneration;
    [animator addCompletion:^(UIViewAnimatingPosition position) {
        if (position != UIViewAnimatingPositionEnd && gDKDragActive && gDKDragGeneration == generation) DKListDragEnd();
    }];
}

%end
%end

%group DKListCancelHooks
%hook _UITableViewDragController

- (void)dragInteraction:(UIDragInteraction *)interaction item:(UIDragItem *)item willAnimateCancelWithAnimator:(id<UIDragAnimating>)animator {
    %orig;
    DKListDragAwait(interaction.view, animator);
}

%end
%end

%group DKListDropHooks
%hook _UITableViewDropController

- (void)dropInteraction:(UIDropInteraction *)interaction item:(UIDragItem *)item willAnimateDropWithAnimator:(id<UIDragAnimating>)animator {
    %orig;
    DKListDragAwait(interaction.view, animator);
}

%end
%end

%ctor {
    // 系统表格的拖放控制器为私有实现：只在其自身实现了对应回调时接管，未实现的回调不补加。
    Class drag = NSClassFromString(@"_UITableViewDragController");
    Class drop = NSClassFromString(@"_UITableViewDropController");
    if ([drag instancesRespondToSelector:@selector(dragInteraction:willAnimateLiftWithAnimator:session:)]) { %init(DKListLiftHooks); }
    if ([drag instancesRespondToSelector:@selector(dragInteraction:item:willAnimateCancelWithAnimator:)]) { %init(DKListCancelHooks); }
    if ([drop instancesRespondToSelector:@selector(dropInteraction:item:willAnimateDropWithAnimator:)]) { %init(DKListDropHooks); }
}
