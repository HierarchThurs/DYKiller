// DKSettingsInternal.h — 设置模块内部接口：注册表、建页收尾、三类锁、可排序列表、ⓘ 文案与弹层。

#ifndef DKSettingsInternal_h
#define DKSettingsInternal_h

#import "DKSettings.h"

@class DKSettingsPage;

// 抖音设置行的 cell 类型：开关行与可点击跳转行。
static const NSInteger kDKSettingsCellSwitch = 6;
static const NSInteger kDKSettingsCellAction = 26;

#ifdef __cplusplus
extern "C" {
#endif

#pragma mark - 注册表（DKSettingsMenu.xm）

/// 用已登记的 builder 新建该键的项；未登记返回 nil。
AWESettingItemModel *DKSettingsBuildItem(NSString *key);

/// 已登记的全部键：先按布局表从上到下，未写进布局表的按字母序排在后面。
NSArray<NSString *> *DKSettingsRegisteredKeys(void);

/// page 上 identifier 对应的项；page 不是 DYKiller 设置页或没有该项时返回 nil。
AWESettingItemModel *DKSettingsFindItem(UIViewController *page, NSString *identifier);

/// 依次交出 page 上的每一项；page 不是 DYKiller 设置页时不调用。
void DKSettingsEnumerateItems(UIViewController *page, void (^block)(AWESettingItemModel *item));

/// 当前显示的 DYKiller 设置页，弹窗与刷新都以它为宿主。
UIViewController *DKSettingsCurrentPage(void);

/// 页面的分区数据（DYKiller 页面才有值）；不是本插件的页返回 nil。
NSArray *DKSettingsPageSections(UIViewController *page);

/// 页面的表格；不是本插件的页或表格不可用时返回 nil。
UITableView *DKSettingsPageTableView(UIViewController *page);

/// 按布局表的子页定义建页（不推入导航栈）。子页入口与搜索跳转共用同一个建页口径。
AWESettingBaseViewController *DKSettingsBuildPage(DKSettingsPage *spec);

/// 设置值改变后调用：重算当前页的联动锁，只刷新可用态或显示值变化的行，被点的开关保留切换动画。
void DKSettingsValuesChanged(void);

/// 登记页面重载前（含从子页返回）执行的回调，用于同步该行的动态标题或详情。
void DKSettingsOnReload(AWESettingItemModel *item, void (^onReload)(AWESettingItemModel *item));

/// 抖音当前主题对应的界面外观：设置页与其弹出层按它覆盖深浅色（取 AWEUIThemeManager，缺失时取窗口场景外观）。
UIUserInterfaceStyle DKSettingsThemeStyle(UIView *view);

#pragma mark - 行增强（DKSettingsCell.xm）

/// 刷新设置行上的 ⓘ 按钮、破坏性项的红色标题与图标、列表行外观。
void DKSettingsCellRefresh(AWESettingsTableViewCell *cell);

/// ⓘ 按钮与拖动柄的着色：随深浅色解析的次要标签色。
UIColor *DKSettingsAccessoryTint(void);

#pragma mark - 项标记（DKSettingsItems.xm）

/// 项上挂的 ⓘ 说明；没有返回 nil。
NSString *DKSettingsItemInfo(AWESettingItemModel *item);

/// 是否单选项（联动原因写「需先设置」而非「需先开启」）。
BOOL DKSettingsItemIsChoice(AWESettingItemModel *item);

/// 项上的值声明；未声明返回 nil。
NSArray<DKSettingsValue *> *DKSettingsItemValues(AWESettingItemModel *item);
DKSettingsDescribe DKSettingsItemDescribe(AWESettingItemModel *item);
dispatch_block_t DKSettingsItemOnChange(AWESettingItemModel *item);
BOOL DKSettingsItemExcludedFromBackup(AWESettingItemModel *item);
BOOL DKSettingsItemNeedsRestart(AWESettingItemModel *item);
BOOL DKSettingsItemIsDestructive(AWESettingItemModel *item);

/// 弹出滑条弹窗，锚在 item 所在行；拖动时 apply(值, NO)，点「完成」apply(值, YES)。detail 给读数，note 给读数后的提示，可空。
void DKSettingsPresentSlider(AWESettingItemModel *item, NSString *title, NSString *message,
                             NSInteger minimum, NSInteger maximum, NSInteger value,
                             NSString *(^detail)(NSInteger value), NSString *(^note)(NSInteger value),
                             void (^apply)(NSInteger value, BOOL finish));

/// 按 lockedValue 显示开关状态或单选文字；lockedValue 为 nil 时照存值显示。只处理标准开关与单选，
/// 其他项不动。显示有变化时返回 YES。
BOOL DKSettingsShowValue(AWESettingItemModel *item, NSNumber *lockedValue);

#pragma mark - 收尾与联动锁（DKSettingsLock.m）

/// 建页收尾：卡片配色、图标、记下 builder 给的可用态，并按系统版本上玻璃锁。DYKiller 页面的每一项都要过一遍。
void DKSettingsPrepareItem(AWESettingItemModel *item, NSString *icon);

/// 是否经过 DKSettingsPrepareItem 的项（cell 与页面 hook 只处理这类项）。
BOOL DKSettingsIsOwnItem(AWESettingItemModel *item);

/// 项按 key 的前置与阻断关系上锁（默认按 identifier）。在 DKSettingsPrepareItem 之前调用。
void DKSettingsSetLockKey(AWESettingItemModel *item, NSString *key);

/// 按前置关系重算各项可用态：可用 = builder 给的可用态 && 未被玻璃锁 && 前置项都已生效；带显示值的阻断项成立时
/// 按该值显示。返回可用态或显示有变化的项。
NSArray<AWESettingItemModel *> *DKSettingsApplyLocks(NSArray *sections);

/// 被联动锁时的原因，如「需先开启「悬浮玻璃底栏」」；未被联动锁返回 nil。
BOOL DKSettingsKeyIsLocked(NSString *key);
NSString *DKSettingsKeyLockReason(NSString *key);
NSString *DKSettingsLockReason(AWESettingItemModel *item);

#pragma mark - 可排序列表（List/）

/// 建页时把一项展开成页面上的行并逐个收尾：列表锚点展开为逐值行、「添加」行与附加行，其余项原样。
NSArray<AWESettingItemModel *> *DKSettingsListExpand(AWESettingItemModel *item, NSString *icon);

/// 页面出现时调用：页上有列表时接管表格的拖动排序。
void DKSettingsListAttach(UIViewController *page);

/// 搜索索引用的标题：列表展开出的行返回 nil（不单列），锚点返回登记时的标题，其余项返回当前标题。
NSString *DKSettingsSearchTitle(AWESettingItemModel *item);

/// 设置行布局后调用：列表行右侧显示拖动柄（代替箭头），其他行收起。
void DKSettingsListLayoutCell(AWESettingsTableViewCell *cell);

/// 按下点落在列表行拖动柄上时不高亮该行，长按直接浮起。
BOOL DKSettingsListAllowsHighlight(UITableView *tableView, NSIndexPath *indexPath);

#pragma mark - 弹层（DKSettingsPopup.m）

/// 在 source 旁弹说明气泡。点气泡无反应；点外部只收起气泡，这一下不传给下面的控件。
void DKSettingsShowTip(UIView *source, NSString *text);

/// 弹作者信息卡片，host 用来取窗口与深浅色。
void DKSettingsShowAuthorCard(UIView *host);

#ifdef __cplusplus
}
#endif

#endif /* DKSettingsInternal_h */
