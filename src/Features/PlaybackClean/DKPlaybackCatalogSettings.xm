// DKPlaybackCatalogSettings.xm — 播放页动态目录的设置页：区域统一档位、按分组展示的已收录类型，以及自定义名称。
#import "DKPlaybackCatalog.h"
#import "DKPlaybackClean.h"
#import "DKCatalogSettings.h"
#import "DKKeys.h"

static NSString *DKCatalogPageTitle(DKPlaybackCatalogKind kind) {
    return kind == DKPlaybackCatalogAnchors ? @"昵称上方标签" : @"底部相关栏目";
}

static NSString *DKCatalogMasterTitle(DKPlaybackCatalogKind kind) {
    return kind == DKPlaybackCatalogAnchors ? @"全部昵称上方标签" : @"全部底栏相关";
}

static NSString *DKCatalogPageKey(DKPlaybackCatalogKind kind) {
    return kind == DKPlaybackCatalogAnchors ? DKKeyPlaybackAnchorsPage : DKKeyPlaybackBottomBarsPage;
}

static NSString *DKCatalogRenameKey(DKPlaybackCatalogKind kind) {
    return kind == DKPlaybackCatalogAnchors ? DKKeyPlaybackAnchorRenamePage : DKKeyPlaybackBottomBarRenamePage;
}

static void DKCatalogRefresh(void) {
    DKPlaybackCleanRefresh();
}

// 区域专属的统一项，排在统一档位之后。
static NSArray<AWESettingItemModel *> *DKCatalogExtraMasterItems(DKPlaybackCatalogKind kind) {
    if (kind != DKPlaybackCatalogBottomBars) return @[];
    AWESettingItemModel *transparent = DKMakeSwitch(DKKeyPlaybackBottomBarTransparent, @"底部相关背景透明",
        @"去掉相关搜索、合集、热点等全部底部相关栏目的背景和内部底色，只保留文字与图标；点击区域不变。");
    transparent.svgIconImageName = @"ic_rectangleonrectangleup_outlined_20";
    DKSettingsOnChange(transparent, ^{ DKCatalogRefresh(); });
    return @[ transparent ];
}

// 落盘值依次为：统一档位、目录值（DKCatalogValues）、底部栏目背景透明。
static NSString *DKCatalogDescription(DKPlaybackCatalogKind kind, NSArray *values, BOOL brief) {
    NSArray<NSString *> *options = DKCatalogModeOptions();
    NSInteger master = [values[0] isKindOfClass:NSNumber.class] ? [values[0] integerValue] : 0;
    NSString *head = [NSString stringWithFormat:@"全部%@", options[MIN(2, MAX(0, master))]];
    DKCatalog *catalog = DKPlaybackCatalogOf(kind);
    NSUInteger adjusted = 0;
    NSArray<NSString *> *parts = DKCatalogDescribeValues(values, 1, catalog, &adjusted);
    if (brief) return [head stringByAppendingFormat:@" · 独立调整 %lu 项", (unsigned long)adjusted];
    NSMutableArray<NSString *> *full = [NSMutableArray arrayWithObject:head];
    [full addObjectsFromArray:parts];
    NSUInteger transparent = 1 + DKCatalogValues(catalog).count;
    if (kind == DKPlaybackCatalogBottomBars && transparent < values.count
        && [values[transparent] isKindOfClass:NSNumber.class] && [values[transparent] boolValue]) {
        [full addObject:@"背景透明"];
    }
    return [full componentsJoinedByString:@"、"];
}

static void DKCatalogOpen(DKPlaybackCatalogKind kind, UIViewController *presenter) {
    DKCatalog *catalog = DKPlaybackCatalogOf(kind);
    AWESettingItemModel *master = DKMakeChoice(DKPlaybackCatalogMasterKey(kind), DKCatalogMasterTitle(kind), DKCatalogModeOptions());
    DKSettingsWithInfo(master, @"显示：由下方各项独立配置；隐藏或移除：统一处理下面所有分区，暂停收录，保留各项原选择。");
    master.svgIconImageName = @"ic_eyeslash_outlined_20";
    DKSettingsOnChange(master, ^{ DKCatalogRefresh(); });

    NSMutableArray<AWESettingSectionModel *> *sections = [NSMutableArray array];
    NSArray *masterItems = [@[ master ] arrayByAddingObjectsFromArray:DKCatalogExtraMasterItems(kind)];
    [sections addObject:DKSettingsMakeSection(@"统一设置", nil, masterItems)];
    __block NSUInteger total = 0;
    [catalog.groups enumerateObjectsUsingBlock:^(DKCatalogGroup *group, NSUInteger index, __unused BOOL *stop) {
        NSArray<AWESettingItemModel *> *rows = DKCatalogModeRows(catalog, index,
            @"显示：按抖音原样显示；隐藏：保留位置与点击；移除：取消点击并收起占位。", ^{ DKCatalogRefresh(); });
        if (!rows.count) return;
        total += rows.count;
        [sections addObject:DKSettingsMakeSection(DKCatalogGroupTitle(group), nil, rows)];
    }];
    if (total) {
        AWESettingItemModel *rename = DKCatalogRenameItem(DKCatalogRenameKey(kind), @[ catalog ],
            @"给不直观的类型起一个自己看得懂的名字，例如把「视频｜xxx的付费视频」改成「付费视频锚点」。",
            @"先浏览带有这类入口的作品，再回来命名。");
        [sections addObject:DKSettingsMakeSection(@"名称", nil, @[ rename ])];
    }
    NSString *note = @"浏览作品时自动收录遇到的类型；未遇到的类型不会出现在列表中。"
        @"顶部选择隐藏或移除时，下面所有分区一起生效并暂停收录，恢复显示后按各项原选择处理。";
    if (!total) note = [@"尚未收录类型，先浏览带有此类入口的作品，再回到这里配置。\n" stringByAppendingString:note];
    DKSettingsPushNotedSections(presenter, DKCatalogPageTitle(kind), note, sections);
}

static void DKCatalogRegister(DKPlaybackCatalogKind kind) {
    NSString *pageKey = DKCatalogPageKey(kind);
    DKSettingsRegister(pageKey, ^{
        AWESettingItemModel *item = DKMakeAction(pageKey, DKCatalogPageTitle(kind), nil,
            ^(__unused AWESettingItemModel *row, UIViewController *presenter) { DKCatalogOpen(kind, presenter); });
        NSMutableArray<DKSettingsValue *> *values = [NSMutableArray arrayWithObject:
            [DKSettingsValue integerWithKey:DKPlaybackCatalogMasterKey(kind) minimum:0 maximum:2]];
        [values addObjectsFromArray:DKCatalogValues(DKPlaybackCatalogOf(kind))];
        if (kind == DKPlaybackCatalogBottomBars) [values addObject:[DKSettingsValue boolWithKey:DKKeyPlaybackBottomBarTransparent]];
        DKSettingsWithValues(item, values, ^NSString *(NSArray *stored, BOOL brief) {
            return DKCatalogDescription(kind, stored, brief);
        });
        return DKSettingsOnChange(item, ^{ DKCatalogRefresh(); });
    });
}

%ctor {
    DKCatalogRegister(DKPlaybackCatalogAnchors);
    DKCatalogRegister(DKPlaybackCatalogBottomBars);
}
