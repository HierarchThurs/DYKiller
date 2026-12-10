// DKSettingsListInternal.h — 可排序列表各部分之间的内部接口：行归属、卡片形状、拖动状态与行外观。

#import "DKSettingsInternal.h"

#ifdef __cplusplus
extern "C" {
#endif

#pragma mark - 行归属（DKSettingsList.xm）

DKSettingsList *DKListOwning(AWESettingItemModel *item);
/// 逐值行在列表中的实时位置；锚点与附加行为 nil。
NSNumber *DKListIndex(AWESettingItemModel *item);
NSRange DKListRowRange(NSArray *items, DKSettingsList *list);
/// 可拖动排序的逐值行所属的列表；灰显的行为 nil。
DKSettingsList *DKListOfRow(AWESettingItemModel *item);
BOOL DKListCardItem(AWESettingItemModel *item);
AWESettingItemModel *DKListItemAt(UIViewController *page, NSIndexPath *indexPath);
NSIndexPath *DKListIndexPathOfItem(UIViewController *page, AWESettingItemModel *item);
NSArray *DKListSectionItems(UIViewController *page, NSInteger section);

#pragma mark - 卡片形状（DKSettingsListCard.xm）

void DKListSyncSectionCorners(UITableView *table, NSUInteger sectionIndex, NSUInteger rowCount);
void DKListLayoutDrag(UITableView *table, NSInteger section);
/// 行布局后为列表卡片换上自有遮罩；card 为 NO 时交还宿主的圆角与分割线。
void DKListLayoutCard(AWESettingsTableViewCell *cell, BOOL card);
UIBezierPath *DKListIsolatedPath(UITableView *tableView, NSIndexPath *indexPath, UITableViewCell *cell, UIView *card);

#pragma mark - 拖动状态（DKSettingsListDrag.xm）

BOOL DKListDragActive(void);
NSUInteger DKListDragGeneration(void);
AWESettingItemModel *DKListDragItem(void);
BOOL DKListDragging(UITableView *table, NSInteger section);
void DKListScheduleDragPass(void);
/// 表格由可排序列表的拖放代理接管，即页面上有可排序列表。
BOOL DKListOwnsTable(UITableView *table);

#pragma mark - 行外观（DKSettingsListCell.m）

UIColor *DKListComposite(NSArray<UIColor *> *layers, UITraitCollection *traits);
UIColor *DKListOpaqueCardColor(UIView *card);
BOOL DKListPointOnHandle(UITableViewCell *cell, CGPoint point);

#ifdef __cplusplus
}
#endif
