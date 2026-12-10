// DKSettingsMenu.xm — 在抖音设置主页注入 DYKiller 入口，并按布局表构建各级设置页。

#import "DKSettingsInternal.h"
#import "DKSettingsLayout.h"
#import "DKKeys.h"
#import "DKSearchOverlay.h"
#import "DKSearchReveal.h"
#import <objc/runtime.h>

static char kDKViewModelKey;   // 手动创建的设置页把 viewModel 挂在这，有值即 DYKiller 页面
static char kDKPageNoteKey;    // 页面顶部说明文字
static char kDKPageNoteViewKey; // 承载顶部说明的表头视图
static char kDKOnReloadKey;    // 页面重载前刷新行标题/详情的回调
static char kDKPageCurrentKey; // 页面行数据已是最新：只被系统弹窗遮挡过，重新出现无需整表重载
static char kDKAlertPresentingKey; // 页面正在弹出系统弹窗

// 顶部说明的排版：左右缩进与抖音分区页脚文字一致（卡片外边距 16 + 文字缩进 16）。
static const CGFloat kDKNoteInset = 32.0;
static const CGFloat kDKNoteTop = 12.0;
static const CGFloat kDKNoteBottom = 4.0;

static NSString *const kDKUnplacedHeader = @"未归类";
static NSString *const kDKEmptyPlaceholder = @"暂无设置项";

#pragma mark - 注册表

static NSMutableDictionary<NSString *, DKSettingItemBuilder> *DKBuilderRegistry(void) {
    static NSMutableDictionary *registry;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ registry = [NSMutableDictionary dictionary]; });
    return registry;
}

void DKSettingsRegister(NSString *key, DKSettingItemBuilder builder) {
    if (!key.length || !builder) return;
    NSMutableDictionary *registry = DKBuilderRegistry();
    if (registry[key]) {
        NSLog(@"[DYKiller] 设置键重复登记，保留首个：%@", key);
        return;
    }
    registry[key] = [builder copy];
}

AWESettingItemModel *DKSettingsBuildItem(NSString *key) {
    if (!key) return nil;
    DKSettingItemBuilder builder = DKBuilderRegistry()[key];
    return builder ? builder() : nil;
}

NSArray<NSString *> *DKSettingsRegisteredKeys(void) {
    NSDictionary *registry = DKBuilderRegistry();
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:registry.count];
    for (NSString *key in DKSettingsLayoutOrderedKeys()) {
        if (registry[key]) [keys addObject:key];
    }
    NSSet<NSString *> *placed = DKSettingsLayoutKeys();
    for (NSString *key in [registry.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![placed containsObject:key]) [keys addObject:key];
    }
    return keys;
}

#pragma mark - 当前页

// 当前显示的 DYKiller 设置页；子页出现时由 viewWillAppear 接管。
static __weak AWESettingBaseViewController *gSettingsPresenter = nil;
static NSHashTable<AWESettingBaseViewController *> *gDKSettingsPages = nil;

UIUserInterfaceStyle DKSettingsThemeStyle(UIView *view) {
    Class manager = %c(AWEUIThemeManager);
    if (manager && [manager respondsToSelector:@selector(isLightTheme)]) {
        return [manager isLightTheme] ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    }
    UIUserInterfaceStyle style = view.window.windowScene.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}

// 抖音主窗口钉死浅色且设置行收不到主题切换：设置页及其弹出的控制器按抖音主题覆盖深浅色，页内系统动态色与插件动态色随之解析；
// 抖音在主题切换时会重写行内图标，可见行再补一次行增强。
static void DKSettingsApplyThemeToPage(AWESettingBaseViewController *page) {
    if (!page) return;
    UIUserInterfaceStyle style = DKSettingsThemeStyle(page.viewIfLoaded);
    if (page.overrideUserInterfaceStyle != style) page.overrideUserInterfaceStyle = style;
    UIViewController *presented = page.presentedViewController;
    if (presented && presented.overrideUserInterfaceStyle != style) presented.overrideUserInterfaceStyle = style;
    if (!page.isViewLoaded) return;
    Class cellClass = %c(AWESettingsTableViewCell);
    for (UITableViewCell *cell in DKSettingsPageTableView(page).visibleCells) {
        if (cellClass && [cell isKindOfClass:cellClass]) DKSettingsCellRefresh((AWESettingsTableViewCell *)cell);
    }
}

UIViewController *DKSettingsCurrentPage(void) {
    return gSettingsPresenter;
}

static AWESettingsViewModel *DKPageViewModel(UIViewController *page) {
    return page ? objc_getAssociatedObject(page, &kDKViewModelKey) : nil;
}

UITableView *DKSettingsPageTableView(UIViewController *page) {
    if (![page respondsToSelector:@selector(tableView)]) return nil;
    UITableView *table = ((AWESettingBaseViewController *)page).tableView;
    return [table isKindOfClass:UITableView.class] ? table : nil;
}

AWESettingItemModel *DKSettingsFindItem(UIViewController *page, NSString *identifier) {
    for (AWESettingSectionModel *section in DKPageViewModel(page).sectionDataArray) {
        for (AWESettingItemModel *item in section.itemArray) {
            if ([item.identifier isEqualToString:identifier]) return item;
        }
    }
    return nil;
}

void DKSettingsEnumerateItems(UIViewController *page, void (^block)(AWESettingItemModel *item)) {
    if (!block) return;
    for (AWESettingSectionModel *section in DKPageViewModel(page).sectionDataArray) {
        for (AWESettingItemModel *item in section.itemArray) block(item);
    }
}

void DKSettingsOnReload(AWESettingItemModel *item, void (^onReload)(AWESettingItemModel *item)) {
    if (!item) return;
    objc_setAssociatedObject(item, &kDKOnReloadKey, [onReload copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
}

void DKSettingsReloadCurrentPage(void) {
    UIViewController *page = gSettingsPresenter;
    DKSettingsEnumerateItems(page, ^(AWESettingItemModel *item) {
        void (^onReload)(AWESettingItemModel *) = objc_getAssociatedObject(item, &kDKOnReloadKey);
        if (onReload) onReload(item);
    });
    DKSettingsApplyLocks(DKPageViewModel(page).sectionDataArray);
    [DKSettingsPageTableView(page) reloadData];
}

NSArray *DKSettingsPageSections(UIViewController *page) {
    return DKPageViewModel(page).sectionDataArray;
}

void DKSettingsValuesChanged(void) {
    UIViewController *page = gSettingsPresenter;
    NSArray<AWESettingItemModel *> *changed = DKSettingsApplyLocks(DKPageViewModel(page).sectionDataArray);
    for (AWESettingItemModel *item in changed) {
        if ([item respondsToSelector:@selector(refreshCell)]) [item refreshCell];
        else { [DKSettingsPageTableView(page) reloadData]; break; }
    }
}

#pragma mark - 建页

AWESettingSectionModel *DKSettingsMakeSection(NSString *header, NSString *footer, NSArray<AWESettingItemModel *> *items) {
    AWESettingSectionModel *section = [[%c(AWESettingSectionModel) alloc] init];
    section.sectionHeaderTitle = header;
    section.sectionHeaderHeight = 40;
    section.type = 0;
    section.itemArray = items;
    if (footer.length && [section respondsToSelector:@selector(setSectionFooterTitle:)]) {
        section.sectionFooterTitle = footer;
        if ([section respondsToSelector:@selector(setUseNewFooterLayout:)]) section.useNewFooterLayout = YES;
    }
    return section;
}

static void DKSetNavigationTitle(UIViewController *page, NSString *title) {
    for (UIView *sub in page.view.subviews) {
        if (![sub isKindOfClass:%c(AWENavigationBar)]) continue;
        AWENavigationBar *bar = (AWENavigationBar *)sub;
        if ([bar respondsToSelector:@selector(titleLabel)]) bar.titleLabel.text = title;
        return;
    }
}

static void DKShowEmptyPlaceholder(UIViewController *page) {
    UITableView *table = DKSettingsPageTableView(page);
    if (!table) return;
    UILabel *label = [[UILabel alloc] init];
    label.text = kDKEmptyPlaceholder;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:13.0];
    label.textColor = UIColor.secondaryLabelColor;
    table.backgroundView = label;
}

// 手动建一个设置页：卡片样式要在 viewDidLoad 前设好（抖音在那里按 useCardUIStyle 配样式）。
static AWESettingBaseViewController *DKMakeSettingsPage(NSString *title, NSArray *sections) {
    AWESettingBaseViewController *page = [[%c(AWESettingBaseViewController) alloc] init];
    if (!gDKSettingsPages) gDKSettingsPages = [NSHashTable weakObjectsHashTable];
    [gDKSettingsPages addObject:page];
    page.overrideUserInterfaceStyle = DKSettingsThemeStyle(nil);
    if ([page respondsToSelector:@selector(setUseCardUIStyle:)]) page.useCardUIStyle = YES;
    if ([page respondsToSelector:@selector(setColorStyle:)]) page.colorStyle = 2;

    AWESettingsViewModel *viewModel = [[%c(AWESettingsViewModel) alloc] init];
    if ([viewModel respondsToSelector:@selector(setColorStyle:)]) viewModel.colorStyle = 2;
    viewModel.sectionDataArray = sections;
    objc_setAssociatedObject(page, &kDKViewModelKey, viewModel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKSettingsApplyLocks(sections);

    BOOL empty = sections.count == 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKSetNavigationTitle(page, title);
        if (empty) DKShowEmptyPlaceholder(page);
    });
    return page;
}

// 顶部说明文字：字体与颜色取抖音分区页脚的说明文字，取不到时用 13pt 次要文字色；行数不限。
static UILabel *DKMakeNoteLabel(NSString *note) {
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.font = [UIFont systemFontOfSize:13.0];
    label.textColor = UIColor.secondaryLabelColor;
    Class footerClass = NSClassFromString(@"AWESettingsTableSectionFooterView");
    if ([footerClass instancesRespondToSelector:@selector(footerNoticeLabel)]) {
        AWESettingsTableSectionFooterView *footer = [[footerClass alloc] initWithReuseIdentifier:nil];
        UILabel *sample = footer.footerNoticeLabel;
        if ([sample isKindOfClass:UILabel.class]) {
            if (sample.font) label.font = sample.font;
            if (sample.textColor) label.textColor = sample.textColor;
        }
    }
    label.text = note;
    return label;
}

// 顶部说明放在表头视图里，按表格宽度算出完整高度；宽度或高度变了才重设表头。
static void DKLayoutPageNote(UIViewController *page) {
    NSString *note = objc_getAssociatedObject(page, &kDKPageNoteKey);
    UITableView *table = note.length ? DKSettingsPageTableView(page) : nil;
    CGFloat width = CGRectGetWidth(table.bounds);
    if (!table || width <= kDKNoteInset * 2.0) return;
    UIView *header = objc_getAssociatedObject(page, &kDKPageNoteViewKey);
    if (!header) {
        header = [[UIView alloc] initWithFrame:CGRectZero];
        [header addSubview:DKMakeNoteLabel(note)];
        objc_setAssociatedObject(page, &kDKPageNoteViewKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UILabel *label = header.subviews.firstObject;
    CGFloat textWidth = width - kDKNoteInset * 2.0;
    CGFloat textHeight = ceil([label sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    CGRect frame = CGRectMake(0.0, 0.0, width, kDKNoteTop + textHeight + kDKNoteBottom);
    if (table.tableHeaderView == header && CGRectEqualToRect(header.frame, frame)) return;
    label.frame = CGRectMake(kDKNoteInset, kDKNoteTop, textWidth, textHeight);
    header.frame = frame;
    table.tableHeaderView = header;
}

static void DKPushPage(UIViewController *presenter, AWESettingBaseViewController *page) {
    UINavigationController *nav = presenter.navigationController;
    if (nav && page) [nav pushViewController:page animated:YES];
}

static NSArray<AWESettingSectionModel *> *DKBuildSections(NSArray<DKSettingsSection *> *layout);

// 子页 / 动作入口；图标由 DKSettingsPrepareItem 统一挂上。
static AWESettingItemModel *DKMakeEntry(NSString *identifier, NSString *title) {
    AWESettingItemModel *item = [[%c(AWESettingItemModel) alloc] init];
    item.identifier = identifier;
    item.title = title;
    item.detail = @"";
    item.type = 0;
    item.cellType = kDKSettingsCellAction;
    item.isEnable = YES;
    return item;
}

static AWESettingItemModel *DKMakePageEntry(DKSettingsPage *spec) {
    AWESettingItemModel *item = DKMakeEntry(spec.identifier, spec.title);
    __weak AWESettingItemModel *weakItem = item;
    item.cellTappedBlock = ^{
        UIViewController *presenter = DKSettingsCurrentPage();
        if (!presenter || !weakItem.isEnable) return;
        AWESettingBaseViewController *page = DKSettingsBuildPage(spec);
        NSArray<NSString *> *parentPath = DKSearchPagePath(presenter);
        if (parentPath) DKSearchSetPagePath(page, [parentPath arrayByAddingObject:spec.identifier]);
        DKPushPage(presenter, page);
    };
    return item;
}

static AWESettingItemModel *DKMakeLinkEntry(DKSettingsLink *spec) {
    AWESettingItemModel *item = DKMakeEntry(spec.title, spec.title);
    item.cellTappedBlock = ^{
        UIViewController *presenter = DKSettingsCurrentPage();
        if (!presenter) return;
        switch (spec.action) {
            case DKSettingsLinkAuthor: DKSettingsShowAuthorCard(presenter.view); break;
        }
    };
    return item;
}

// 布局分区 → 抖音分区；未登记的键与空分区跳过，列表锚点展开成多行。
static NSArray<AWESettingSectionModel *> *DKBuildSections(NSArray<DKSettingsSection *> *layout) {
    NSMutableArray<AWESettingSectionModel *> *sections = [NSMutableArray array];
    for (DKSettingsSection *spec in layout) {
        NSMutableArray<AWESettingItemModel *> *items = [NSMutableArray array];
        for (id row in spec.rows) {
            AWESettingItemModel *item = nil;
            NSString *icon = nil;
            if ([row isKindOfClass:DKSettingsRow.class]) {
                item = DKSettingsBuildItem(((DKSettingsRow *)row).key);
                icon = ((DKSettingsRow *)row).icon;
            } else if ([row isKindOfClass:DKSettingsPage.class]) {
                item = DKMakePageEntry(row);
                icon = ((DKSettingsPage *)row).icon;
            } else if ([row isKindOfClass:DKSettingsLink.class]) {
                item = DKMakeLinkEntry(row);
                icon = ((DKSettingsLink *)row).icon;
            }
            if (item) [items addObjectsFromArray:DKSettingsListExpand(item, icon)];
        }
        if (items.count) [sections addObject:DKSettingsMakeSection(spec.header, spec.footer, items)];
    }
    return sections;
}

AWESettingBaseViewController *DKSettingsBuildPage(DKSettingsPage *spec) {
    if (!spec) return nil;
    AWESettingBaseViewController *page = DKMakeSettingsPage(spec.title, DKBuildSections(spec.sections));
    if (spec.note.length) objc_setAssociatedObject(page, &kDKPageNoteKey, spec.note, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return page;
}

// 已登记却没写进布局表的键，放进一级页末尾，提醒补布局表。
static AWESettingSectionModel *DKBuildUnplacedSection(void) {
    NSSet<NSString *> *placed = DKSettingsLayoutKeys();
    NSArray<NSString *> *keys = [DKBuilderRegistry().allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<AWESettingItemModel *> *items = [NSMutableArray array];
    for (NSString *key in keys) {
        if ([placed containsObject:key]) continue;
        AWESettingItemModel *item = DKSettingsBuildItem(key);
        if (!item) continue;
        DKSettingsPrepareItem(item, nil);
        [items addObject:item];
    }
    return items.count ? DKSettingsMakeSection(kDKUnplacedHeader, nil, items) : nil;
}

static AWESettingBaseViewController *DKMakeMainPage(void) {
    NSMutableArray *sections = [DKBuildSections(DKSettingsLayoutMain()) mutableCopy];
    AWESettingSectionModel *unplaced = DKBuildUnplacedSection();
    if (unplaced) [sections addObject:unplaced];

    AWESettingBaseViewController *page = DKMakeSettingsPage(@"DYKiller", sections);
    DKSearchSetPagePath(page, @[]);
    gSettingsPresenter = page;
    return page;
}

static void DKShowSettings(UIViewController *rootVC) {
    if (!rootVC) return;
    DKPushPage(rootVC, DKMakeMainPage());
}

void DKSettingsOpenMain(UIViewController *presenter) {
    if (!presenter.navigationController) return;
    AWESettingBaseViewController *page = DKMakeMainPage();
    page.hidesBottomBarWhenPushed = YES;
    DKPushPage(presenter, page);
}

void DKSettingsPushSections(UIViewController *presenter, NSString *title, NSArray<AWESettingSectionModel *> *sections) {
    DKSettingsPushNotedSections(presenter, title, nil, sections);
}

void DKSettingsPushNotedSections(UIViewController *presenter, NSString *title, NSString *note,
                                 NSArray<AWESettingSectionModel *> *sections) {
    if (!presenter.navigationController || sections.count == 0) return;
    for (AWESettingSectionModel *section in sections) {
        for (AWESettingItemModel *item in section.itemArray) DKSettingsPrepareItem(item, nil);
    }
    AWESettingBaseViewController *page = DKMakeSettingsPage(title, sections);
    if (note.length) objc_setAssociatedObject(page, &kDKPageNoteKey, [note copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    DKPushPage(presenter, page);
}

void DKSettingsPushPage(UIViewController *presenter, NSString *title, NSString *sectionHeader,
                        NSArray<AWESettingItemModel *> *items) {
    if (items.count == 0) return;
    DKSettingsPushSections(presenter, title, @[ DKSettingsMakeSection(sectionHeader, nil, items) ]);
}

#pragma mark - 钩子

static AWESettingItemModel *DKOwnItemAtIndexPath(AWESettingBaseViewController *page, NSIndexPath *indexPath) {
    NSArray *sections = DKPageViewModel(page).sectionDataArray;
    if (indexPath.section >= (NSInteger)sections.count) return nil;
    NSArray *items = ((AWESettingSectionModel *)sections[indexPath.section]).itemArray;
    if (indexPath.row >= (NSInteger)items.count) return nil;
    AWESettingItemModel *item = items[indexPath.row];
    return DKSettingsIsOwnItem(item) ? item : nil;
}

static BOOL DKIsModalOverlayController(UIViewController *controller) {
    return [controller isKindOfClass:UIAlertController.class]
        || [controller isKindOfClass:UIColorPickerViewController.class];
}

%hook AWESettingBaseViewController

// 手动创建的设置页 viewModel 为 nil 时，回落到我们挂载的关联对象。
- (AWESettingBaseViewModel *)viewModel {
    AWESettingBaseViewModel *orig = %orig;
    if (!orig) return objc_getAssociatedObject(self, &kDKViewModelKey);
    return orig;
}

// 本插件的页面首次出现或从子页面返回时接回弹窗宿主，重算联动锁并刷新各行。
// 弹窗与系统颜色选择器弹出与关闭时页面同样收到消失与出现回调，抖音的弹出钩子还会在弹窗关闭后异步再补发一次出现回调；
// 弹窗内的改动已由各自的增量刷新落到行上，只被弹窗遮挡过的页面每次重新出现都不再整表重载，以免打断行动画。
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (!DKPageViewModel(self)) return;
    gSettingsPresenter = self;
    if (![objc_getAssociatedObject(self, &kDKPageCurrentKey) boolValue]) {
        DKSettingsReloadCurrentPage();
        objc_setAssociatedObject(self, &kDKPageCurrentKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DKSettingsListAttach(self);
    DKSearchAttach(self);
}

// 抖音在弹出过程中同步回调 viewWillDisappear:，此时 presentedViewController 尚未赋值，弹出前先记下模态遮挡。
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    BOOL own = DKPageViewModel(self) != nil;
    if (own && controller) controller.overrideUserInterfaceStyle = DKSettingsThemeStyle(self.view);
    BOOL overlay = own && DKIsModalOverlayController(controller);
    if (overlay) objc_setAssociatedObject(self, &kDKAlertPresentingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    if (overlay) objc_setAssociatedObject(self, &kDKAlertPresentingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (!DKPageViewModel(self)) return;
    BOOL overlay = [objc_getAssociatedObject(self, &kDKAlertPresentingKey) boolValue]
        || DKIsModalOverlayController(self.presentedViewController);
    if (overlay) {
        DKSearchCollapseIfNeeded(self);
    } else {
        objc_setAssociatedObject(self, &kDKPageCurrentKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKSearchDetach(self);
    }
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!DKPageViewModel(self)) return;
    DKSearchConsumePendingReveal(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKLayoutPageNote(self);
    DKSearchUpdateInsets(self);
}

// 抖音点行时直接调 cellTappedBlock，不看 isEnable；灰显项与只读展示行在这里拦下。
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    AWESettingItemModel *item = DKPageViewModel(self) ? DKOwnItemAtIndexPath(self, indexPath) : nil;
    if (item && (!item.isEnable || (item.cellType == kDKSettingsCellAction && !item.cellTappedBlock))) {
        [tableView deselectRowAtIndexPath:indexPath animated:NO];
        return;
    }
    %orig;
}

%new
- (BOOL)tableView:(UITableView *)tableView shouldHighlightRowAtIndexPath:(NSIndexPath *)indexPath {
    AWESettingItemModel *item = DKPageViewModel(self) ? DKOwnItemAtIndexPath(self, indexPath) : nil;
    if (item && (!item.isEnable || (item.cellType == kDKSettingsCellAction && !item.cellTappedBlock))) return NO;
    return !item || DKSettingsListAllowsHighlight(tableView, indexPath);
}

%end

// 在抖音设置主页插入 DYKiller 分区
%hook AWESettingsViewModel

- (NSArray *)sectionDataArray {
    NSArray *sections = %orig;
    if (![sections isKindOfClass:[NSArray class]]) return sections;

    BOOL isMainPage = NO, exists = NO;
    for (AWESettingSectionModel *s in sections) {
        if (![s respondsToSelector:@selector(sectionHeaderTitle)]) continue;
        if ([s.sectionHeaderTitle isEqualToString:@"账号"])    isMainPage = YES;
        if ([s.sectionHeaderTitle isEqualToString:@"DYKiller"]) exists = YES;
    }
    if (!isMainPage || exists) return sections;

    AWESettingItemModel *entry = [[%c(AWESettingItemModel) alloc] init];
    entry.identifier = @"DYKiller";
    entry.title = @"DYKiller";
    entry.detail = DK_VERSION;
    entry.type = 0;
    entry.svgIconImageName = @"ic_gearsimplify_outlined_20";
    entry.cellType = kDKSettingsCellAction;
    entry.colorStyle = 0;
    entry.isEnable = YES;

    __weak AWESettingsViewModel *weakSelf = self;
    entry.cellTappedBlock = ^{
        __strong AWESettingsViewModel *s = weakSelf;
        DKShowSettings((UIViewController *)s.controllerDelegate);
    };

    AWESettingSectionModel *newSection = [[%c(AWESettingSectionModel) alloc] init];
    newSection.itemArray = @[ entry ];
    newSection.type = 0;
    newSection.sectionHeaderHeight = 40;
    newSection.sectionHeaderTitle = @"DYKiller";

    NSMutableArray *result = [NSMutableArray arrayWithArray:sections];
    [result insertObject:newSection atIndex:0];
    return result;
}

%end

%ctor {
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:@"AWEUIThemeChangeNotification" object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(__unused NSNotification *note) {
        for (AWESettingBaseViewController *page in gDKSettingsPages.allObjects) {
            DKSettingsApplyThemeToPage(page);
        }
    }];
}
