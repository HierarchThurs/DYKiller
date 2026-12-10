// DKSettingsList.xm — 设置页可排序列表：值与行的同步、锚点展开、表格数据源与左滑删除。

#import "DKSettingsListInternal.h"
#import <objc/runtime.h>

@interface UISwipeActionDeleteScanlineView : UIView
@end

static char kDKListKey;        // 锚点 → 列表
static char kDKListOwnerKey;   // 逐值行与附加行 → 列表
static char kDKListIndexKey;   // 逐值行 → 值在列表中的实时位置
static char kDKScanlineMaskKey; // 删除线 → 把它限定在卡片左右边界内的遮罩

@interface DKSettingsList ()
@property (nonatomic, copy) NSArray<NSString *> *(^read)(void);
@property (nonatomic, copy) void (^write)(NSArray<NSString *> *values);
@property (nonatomic, weak) AWESettingItemModel *anchor;
@property (nonatomic, copy) NSString *anchorTitle;     // 锚点登记时的标题，搜索按它列出整个列表
- (void)notifyChange;
- (BOOL)removeValueAtIndex:(NSUInteger)index onPage:(UIViewController *)page;
@end

DKSettingsList *DKListOwning(AWESettingItemModel *item) {
    return item ? objc_getAssociatedObject(item, &kDKListOwnerKey) : nil;
}

NSNumber *DKListIndex(AWESettingItemModel *item) {
    return item ? objc_getAssociatedObject(item, &kDKListIndexKey) : nil;
}

// 分区里属于该列表的逐值行所占的行号范围。
NSRange DKListRowRange(NSArray *items, DKSettingsList *list) {
    NSUInteger first = NSNotFound, last = 0;
    for (NSUInteger row = 0; row < items.count; row++) {
        AWESettingItemModel *item = items[row];
        if (DKListOwning(item) != list || !DKListIndex(item)) continue;
        if (first == NSNotFound) first = row;
        last = row;
    }
    return first == NSNotFound ? NSMakeRange(NSNotFound, 0) : NSMakeRange(first, last - first + 1);
}

// 拖动或增删后原地同步该列表所有逐值行的实时位置与 identifier，避免整区重建。
static void DKListSyncRowIndices(NSArray *items, DKSettingsList *list) {
    NSString *prefix = list.anchor.identifier ?: @"";
    NSUInteger index = 0;
    for (AWESettingItemModel *item in items) {
        if (DKListOwning(item) != list || !DKListIndex(item)) continue;
        item.identifier = [NSString stringWithFormat:@"%@#%lu", prefix, (unsigned long)index];
        objc_setAssociatedObject(item, &kDKListIndexKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        index++;
    }
}

@implementation DKSettingsList

+ (instancetype)listWithRead:(NSArray<NSString *> *(^)(void))read write:(void (^)(NSArray<NSString *> *))write {
    DKSettingsList *list = [[self alloc] init];
    list.read = read;
    list.write = write;
    return list;
}

- (NSArray<NSString *> *)values {
    return (self.read ? self.read() : nil) ?: @[];
}

- (BOOL)canAddTo:(NSArray<NSString *> *)values {
    return self.maximumCount == 0 || values.count < self.maximumCount;
}

- (BOOL)canRemove:(NSString *)value from:(NSArray<NSString *> *)values {
    return !self.removable || self.removable(value, values);
}

- (NSUInteger)indexOfRow:(AWESettingItemModel *)row {
    if (DKListOwning(row) != self) return NSNotFound;
    NSNumber *index = DKListIndex(row);
    return index ? index.unsignedIntegerValue : NSNotFound;
}

- (void)adopt:(AWESettingItemModel *)item index:(NSNumber *)index {
    objc_setAssociatedObject(item, &kDKListOwnerKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(item, &kDKListIndexKey, index, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKSettingsSetLockKey(item, self.anchor.identifier);
    DKSettingsPrepareItem(item, nil);
}

- (AWESettingItemModel *)buildRowForValue:(NSString *)value atIndex:(NSUInteger)index {
    AWESettingItemModel *row = self.row ? self.row(value) : nil;
    if (!row) return nil;
    row.identifier = [NSString stringWithFormat:@"%@#%lu", self.anchor.identifier ?: @"", (unsigned long)index];
    [self adopt:row index:@(index)];
    return row;
}

// 逐值行、已收尾的锚点、附加行，按页面顺序。
- (NSArray<AWESettingItemModel *> *)itemsWithValues:(NSArray<NSString *> *)values {
    AWESettingItemModel *anchor = self.anchor;
    NSMutableArray<AWESettingItemModel *> *items = [NSMutableArray arrayWithCapacity:values.count + 2];
    [values enumerateObjectsUsingBlock:^(NSString *value, NSUInteger index, __unused BOOL *stop) {
        AWESettingItemModel *row = [self buildRowForValue:value atIndex:index];
        if (row) [items addObject:row];
    }];
    [items addObject:anchor];
    for (AWESettingItemModel *extra in self.trailing ? self.trailing(values) : @[]) {
        [self adopt:extra index:nil];
        [items addObject:extra];
    }
    return items;
}

// 当前设置页上锚点所在的分区下标；不在当前页返回 NSNotFound。
- (NSUInteger)sectionOnPage:(UIViewController *)page {
    NSArray *sections = DKSettingsPageSections(page);
    AWESettingItemModel *anchor = self.anchor;
    for (NSUInteger index = 0; anchor && index < sections.count; index++) {
        if ([((AWESettingSectionModel *)sections[index]).itemArray indexOfObjectIdenticalTo:anchor] != NSNotFound) return index;
    }
    return NSNotFound;
}

- (void)notifyChange {
    dispatch_block_t onChange = DKSettingsItemOnChange(self.anchor);
    if (onChange) onChange();
}

// 第一个逐值行在分区里的行号；列表为空时为锚点所在行。
- (NSUInteger)firstRowIn:(NSArray *)items {
    NSRange range = DKListRowRange(items, self);
    return range.location != NSNotFound ? range.location : [items indexOfObjectIdenticalTo:self.anchor];
}

- (void)addValue:(NSString *)value {
    if (!value) return;
    NSArray<NSString *> *values = self.values;
    if (![self canAddTo:values]) return;
    NSUInteger index = self.insertionIndex ? MIN(self.insertionIndex(value, values), values.count) : values.count;
    NSMutableArray<NSString *> *updated = [values mutableCopy];
    [updated insertObject:value atIndex:index];
    if (self.write) self.write([updated copy]);

    UIViewController *page = DKSettingsCurrentPage();
    NSUInteger sectionIndex = [self sectionOnPage:page];
    UITableView *table = DKSettingsPageTableView(page);
    if (sectionIndex != NSNotFound && table) {
        AWESettingSectionModel *section = DKSettingsPageSections(page)[sectionIndex];
        NSMutableArray *items = [section.itemArray mutableCopy];
        NSUInteger first = [self firstRowIn:items];
        AWESettingItemModel *row = [self buildRowForValue:value atIndex:index];
        if (first != NSNotFound && row) {
            NSUInteger insertRow = first + index;
            [items insertObject:row atIndex:insertRow];
            DKListSyncRowIndices(items, self);
            section.itemArray = items;
            NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)insertRow inSection:(NSInteger)sectionIndex];
            [table insertRowsAtIndexPaths:@[ path ] withRowAnimation:UITableViewRowAnimationAutomatic];
            if (![self canAddTo:updated]) DKSettingsSetItemEnabled(self.anchor, NO);
            DKListSyncSectionCorners(table, sectionIndex, items.count);
        }
    }
    [self notifyChange];
}

// 整表替换：仍保留的值沿用原行并移到新位置，去掉的值删行、新增的值插行，其后的「添加」行与附加行随行数变化滑到新位置。
// 表格开始批量更新前会先按数据源完成一次布局，分区数据须在更新块内才换成新行。
- (void)setValues:(NSArray<NSString *> *)updated {
    NSArray<NSString *> *old = self.values;
    if (!updated || [old isEqualToArray:updated]) return;
    if (self.write) self.write([updated copy]);

    UIViewController *page = DKSettingsCurrentPage();
    NSUInteger sectionIndex = [self sectionOnPage:page];
    UITableView *table = DKSettingsPageTableView(page);
    if (sectionIndex != NSNotFound && table) {
        AWESettingSectionModel *section = DKSettingsPageSections(page)[sectionIndex];
        NSMutableArray *items = [section.itemArray mutableCopy];
        NSRange range = DKListRowRange(items, self);
        NSUInteger first = [self firstRowIn:items];
        if (first != NSNotFound) {
            NSArray<AWESettingItemModel *> *oldRows = range.location != NSNotFound ? [items subarrayWithRange:range] : @[];
            // 同一个值的多行按先后顺序依次认领。
            NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *unclaimed = [NSMutableDictionary dictionary];
            for (NSUInteger index = 0; index < oldRows.count && index < old.count; index++) {
                NSMutableArray<NSNumber *> *queue = unclaimed[old[index]];
                if (!queue) unclaimed[old[index]] = queue = [NSMutableArray array];
                [queue addObject:@(index)];
            }
            NSMutableArray<AWESettingItemModel *> *rows = [NSMutableArray arrayWithCapacity:updated.count];
            NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
            NSMutableArray<NSIndexPath *> *added = [NSMutableArray array];
            NSMutableArray<NSArray<NSIndexPath *> *> *moved = [NSMutableArray array];
            for (NSUInteger index = 0; index < updated.count; index++) {
                NSIndexPath *to = [NSIndexPath indexPathForRow:(NSInteger)(first + rows.count) inSection:(NSInteger)sectionIndex];
                NSMutableArray<NSNumber *> *queue = unclaimed[updated[index]];
                if (queue.count) {
                    NSUInteger from = queue.firstObject.unsignedIntegerValue;
                    [queue removeObjectAtIndex:0];
                    [kept addIndex:from];
                    if (from != rows.count) {
                        [moved addObject:@[ [NSIndexPath indexPathForRow:(NSInteger)(first + from) inSection:(NSInteger)sectionIndex], to ]];
                    }
                    [rows addObject:oldRows[from]];
                    continue;
                }
                AWESettingItemModel *row = [self buildRowForValue:updated[index] atIndex:index];
                if (!row) continue;
                [added addObject:to];
                [rows addObject:row];
            }
            NSMutableArray<NSIndexPath *> *removed = [NSMutableArray array];
            for (NSUInteger index = 0; index < oldRows.count; index++) {
                if (![kept containsIndex:index]) {
                    [removed addObject:[NSIndexPath indexPathForRow:(NSInteger)(first + index) inSection:(NSInteger)sectionIndex]];
                }
            }
            [items replaceObjectsInRange:range.location != NSNotFound ? range : NSMakeRange(first, 0) withObjectsFromArray:rows];
            [table performBatchUpdates:^{
                section.itemArray = items;
                DKListSyncRowIndices(items, self);
                [table deleteRowsAtIndexPaths:removed withRowAnimation:UITableViewRowAnimationAutomatic];
                [table insertRowsAtIndexPaths:added withRowAnimation:UITableViewRowAnimationAutomatic];
                for (NSArray<NSIndexPath *> *move in moved) [table moveRowAtIndexPath:move[0] toIndexPath:move[1]];
            } completion:nil];
            DKSettingsSetItemEnabled(self.anchor, [self canAddTo:updated]);
            DKListSyncSectionCorners(table, sectionIndex, items.count);
        }
    }
    [self notifyChange];
}

- (void)replaceValueAtIndex:(NSUInteger)index withValue:(NSString *)value {
    if (!value) return;
    NSMutableArray<NSString *> *updated = [self.values mutableCopy];
    if (index >= updated.count) return;
    updated[index] = value;
    if (self.write) self.write([updated copy]);

    UIViewController *page = DKSettingsCurrentPage();
    NSUInteger sectionIndex = [self sectionOnPage:page];
    UITableView *table = DKSettingsPageTableView(page);
    if (sectionIndex != NSNotFound && table) {
        AWESettingSectionModel *section = DKSettingsPageSections(page)[sectionIndex];
        NSMutableArray *items = [section.itemArray mutableCopy];
        NSRange range = DKListRowRange(items, self);
        AWESettingItemModel *row = [self buildRowForValue:value atIndex:index];
        if (range.location != NSNotFound && index < range.length && row) {
            NSUInteger sectionRow = range.location + index;
            items[sectionRow] = row;
            section.itemArray = items;
            NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)sectionRow inSection:(NSInteger)sectionIndex];
            [UIView performWithoutAnimation:^{
                [table reloadRowsAtIndexPaths:@[ path ] withRowAnimation:UITableViewRowAnimationNone];
            }];
            DKListSyncSectionCorners(table, sectionIndex, items.count);
        }
    }
    [self notifyChange];
}

- (BOOL)removeValueAtIndex:(NSUInteger)index onPage:(UIViewController *)page {
    NSMutableArray<NSString *> *updated = [self.values mutableCopy];
    if (index >= updated.count || ![self canRemove:updated[index] from:updated]) return NO;
    BOOL wasCanAdd = [self canAddTo:updated];
    [updated removeObjectAtIndex:index];
    if (self.write) self.write([updated copy]);

    NSUInteger sectionIndex = [self sectionOnPage:page];
    UITableView *table = DKSettingsPageTableView(page);
    if (sectionIndex != NSNotFound && table) {
        AWESettingSectionModel *section = DKSettingsPageSections(page)[sectionIndex];
        NSMutableArray *items = [section.itemArray mutableCopy];
        NSRange range = DKListRowRange(items, self);
        if (range.location != NSNotFound && index < range.length) {
            NSUInteger sectionRow = range.location + index;
            [items removeObjectAtIndex:sectionRow];
            DKListSyncRowIndices(items, self);
            section.itemArray = items;
            NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)sectionRow inSection:(NSInteger)sectionIndex];
            [table deleteRowsAtIndexPaths:@[ path ] withRowAnimation:UITableViewRowAnimationAutomatic];
            BOOL nowCanAdd = [self canAddTo:updated];
            if (nowCanAdd != wasCanAdd) DKSettingsSetItemEnabled(self.anchor, nowCanAdd);
            DKListSyncSectionCorners(table, sectionIndex, items.count);
        }
    }
    [self notifyChange];
    return YES;
}

@end

AWESettingItemModel *DKSettingsWithList(AWESettingItemModel *anchor, DKSettingsList *list) {
    if (!anchor || !list) return anchor;
    list.anchor = anchor;
    objc_setAssociatedObject(anchor, &kDKListKey, list, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return anchor;
}

NSArray<AWESettingItemModel *> *DKSettingsListExpand(AWESettingItemModel *item, NSString *icon) {
    DKSettingsList *list = item ? objc_getAssociatedObject(item, &kDKListKey) : nil;
    if (!list) {
        DKSettingsPrepareItem(item, icon);
        return item ? @[ item ] : @[];
    }
    NSArray<NSString *> *values = list.values;
    list.anchorTitle = item.title;
    if (list.addTitle.length) item.title = list.addTitle;
    item.isEnable = item.isEnable && [list canAddTo:values];
    DKSettingsPrepareItem(item, icon);
    return [list itemsWithValues:values];
}

NSString *DKSettingsSearchTitle(AWESettingItemModel *item) {
    if (DKListOwning(item)) return nil;
    DKSettingsList *list = item ? objc_getAssociatedObject(item, &kDKListKey) : nil;
    return list.anchorTitle ?: item.title ?: @"";
}

#pragma mark - 表格

AWESettingItemModel *DKListItemAt(UIViewController *page, NSIndexPath *indexPath) {
    NSArray *sections = DKSettingsPageSections(page);
    if (!indexPath || indexPath.section >= (NSInteger)sections.count) return nil;
    NSArray *items = ((AWESettingSectionModel *)sections[indexPath.section]).itemArray;
    return indexPath.row < (NSInteger)items.count ? items[indexPath.row] : nil;
}

// 列表的逐值行、锚点与附加行都归属该列表。
static DKSettingsList *DKListOfAny(AWESettingItemModel *item) {
    return item ? (DKListOwning(item) ?: objc_getAssociatedObject(item, &kDKListKey)) : nil;
}

DKSettingsList *DKListOfRow(AWESettingItemModel *item) {
    return DKListIndex(item) && item.isEnable ? DKListOwning(item) : nil;
}

NSIndexPath *DKListIndexPathOfItem(UIViewController *page, AWESettingItemModel *item) {
    NSArray *sections = item ? DKSettingsPageSections(page) : nil;
    for (NSInteger section = 0; section < (NSInteger)sections.count; section++) {
        NSUInteger row = [((AWESettingSectionModel *)sections[section]).itemArray indexOfObjectIdenticalTo:item];
        if (row != NSNotFound) return [NSIndexPath indexPathForRow:(NSInteger)row inSection:section];
    }
    return nil;
}

NSArray *DKListSectionItems(UIViewController *page, NSInteger section) {
    NSArray *sections = DKSettingsPageSections(page);
    return section < (NSInteger)sections.count ? ((AWESettingSectionModel *)sections[section]).itemArray : nil;
}

// 列表的逐值行、锚点与附加行都以卡片形状由本列表接管。
BOOL DKListCardItem(AWESettingItemModel *item) {
    return DKSettingsIsOwnItem(item) && DKListOfAny(item);
}

#pragma mark - 页面钩子

%hook AWESettingBaseViewController

%new
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    AWESettingItemModel *item = DKListItemAt(self, indexPath);
    DKSettingsList *list = DKListOfRow(item);
    return list && DKListRowRange(DKListSectionItems(self, indexPath.section), list).length > 1;
}

// 表格已把行挪到新位置：分区数据跟着挪，原地重编号并同步圆角与存值，不再整区重建。
%new
- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)destination {
    NSArray *sections = DKSettingsPageSections(self);
    if (source.section != destination.section || source.section >= (NSInteger)sections.count) return;
    AWESettingSectionModel *section = sections[source.section];
    NSMutableArray *items = [section.itemArray mutableCopy];
    AWESettingItemModel *item = source.row < (NSInteger)items.count ? items[source.row] : nil;
    DKSettingsList *list = DKListOfRow(item);
    if (!list || destination.row >= (NSInteger)items.count) return;
    [items removeObjectAtIndex:source.row];
    [items insertObject:item atIndex:destination.row];
    section.itemArray = items;

    NSArray<NSString *> *old = list.values;
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:old.count];
    for (AWESettingItemModel *row in items) {
        NSNumber *index = DKListOwning(row) == list ? DKListIndex(row) : nil;
        if (index && index.unsignedIntegerValue < old.count) [values addObject:old[index.unsignedIntegerValue]];
    }
    if (values.count != old.count) return;
    DKListSyncRowIndices(items, list);
    if (list.write) list.write(values);
    DKListSyncSectionCorners(tableView, (NSUInteger)source.section, items.count);
    [list notifyChange];
}

%new
- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source
       toProposedIndexPath:(NSIndexPath *)proposed {
    DKSettingsList *list = DKListOfRow(DKListItemAt(self, source));
    NSRange range = list ? DKListRowRange(DKListSectionItems(self, source.section), list) : NSMakeRange(NSNotFound, 0);
    if (range.location == NSNotFound) return proposed;
    NSInteger first = (NSInteger)range.location, last = (NSInteger)NSMaxRange(range) - 1;
    NSInteger row = proposed.section < source.section ? first
                  : proposed.section > source.section ? last
                  : MIN(MAX(proposed.row, first), last);
    return [NSIndexPath indexPathForRow:row inSection:source.section];
}

%new
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    AWESettingItemModel *item = DKListItemAt(self, indexPath);
    DKSettingsList *list = DKListOfRow(item);
    NSArray<NSString *> *values = list.values;
    NSUInteger index = [list indexOfRow:item];
    if (!list || index >= values.count || ![list canRemove:values[index] from:values]) return nil;
    __weak UIViewController *weakSelf = self;
    // 破坏性样式下系统按删行收拢左滑中的行与滑动容器；普通样式下在回调里删行，该行会带着滑动容器内的坐标被移回表格，在顶部闪现一帧。
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:nil
        handler:^(__unused UIContextualAction *action, __unused UIView *sourceView, void (^completion)(BOOL)) {
            UIViewController *page = weakSelf;
            NSUInteger current = [list indexOfRow:item];
            completion(page && current != NSNotFound && [list removeValueAtIndex:current onPage:page]);
        }];
    remove.image = [UIImage systemImageNamed:@"trash"];
    remove.backgroundColor = UIColor.systemRedColor;
    UISwipeActionsConfiguration *configuration = [UISwipeActionsConfiguration configurationWithActions:@[ remove ]];
    configuration.performsFirstActionWithFullSwipe = NO;
    return configuration;
}

%end

// 列表卡片在表格中的左右边界：取一张不在左滑中的列表卡片。
static BOOL DKListCardSpan(UITableView *table, CGFloat *minX, CGFloat *maxX) {
    for (UITableViewCell *raw in table.visibleCells) {
        if (raw.superview != table || ![raw respondsToSelector:@selector(itemModel)]) continue;
        AWESettingsTableViewCell *cell = (AWESettingsTableViewCell *)raw;
        UIView *card = [cell respondsToSelector:@selector(containerView)] ? cell.containerView : nil;
        if (!card || !DKListCardItem(cell.itemModel)) continue;
        CGRect rect = [card convertRect:card.bounds toView:table];
        *minX = CGRectGetMinX(rect);
        *maxX = CGRectGetMaxX(rect);
        return YES;
    }
    return NO;
}

%group DKListScanlineHooks
%hook UISwipeActionDeleteScanlineView

// 破坏性删除时系统在表格上插入一条横贯全宽的删除线：本插件列表里以遮罩只露出卡片左右边界之间的一段，线条自身布局与动画不变。
- (void)layoutSubviews {
    %orig;
    UIView *line = self;
    UITableView *table = [line.superview isKindOfClass:UITableView.class] ? (UITableView *)line.superview : nil;
    CGFloat minX = 0.0, maxX = 0.0;
    if (!DKListOwnsTable(table) || !DKListCardSpan(table, &minX, &maxX)) return;
    CALayer *mask = objc_getAssociatedObject(line, &kDKScanlineMaskKey);
    if (!mask) {
        mask = [CALayer layer];
        mask.backgroundColor = UIColor.blackColor.CGColor;
        objc_setAssociatedObject(line, &kDKScanlineMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect span = [table convertRect:CGRectMake(minX, CGRectGetMinY(line.frame), maxX - minX, 1.0) toView:line];
    CGRect bounds = CGRectInset(line.bounds, 0.0, -CGRectGetHeight(table.bounds));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = CGRectMake(CGRectGetMinX(span), CGRectGetMinY(bounds), CGRectGetWidth(span), CGRectGetHeight(bounds));
    if (line.layer.mask != mask) line.layer.mask = mask;
    [CATransaction commit];
}

%end
%end

%ctor {
    %init;
    if (NSClassFromString(@"UISwipeActionDeleteScanlineView")) { %init(DKListScanlineHooks); }
}
