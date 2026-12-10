// DKCatalogSettings.m — 动态目录设置界面的行、重命名页与落盘值。

#import "DKCatalogSettings.h"
#import "DKSettingsInternal.h"

static const NSUInteger kDKCatalogNameMaxWidth = 24;

NSArray<NSString *> *DKCatalogModeOptions(void) {
    return @[ @"显示", @"隐藏", @"移除" ];
}

NSString *DKCatalogGroupTitle(DKCatalogGroup *group) {
    return group.title.length ? group.title : @"已收录类型";
}

static void DKCatalogSetIcon(AWESettingItemModel *item, NSString *icon) {
    if (item && icon.length) item.svgIconImageName = icon;
}

NSArray<AWESettingItemModel *> *DKCatalogModeRows(DKCatalog *catalog, NSUInteger group, NSString *info,
                                                  dispatch_block_t onChange) {
    NSString *icon = group < catalog.groups.count ? catalog.groups[group].icon : nil;
    NSMutableArray<AWESettingItemModel *> *rows = [NSMutableArray array];
    for (DKCatalogEntry *entry in [catalog entriesInGroup:group]) {
        AWESettingItemModel *row = DKMakeChoice([catalog modeKeyForEntry:entry],
            [catalog titleForEntry:entry] ?: entry.identifier, DKCatalogModeOptions());
        DKSettingsWithInfo(row, info);
        DKCatalogSetIcon(row, icon);
        if (onChange) DKSettingsOnChange(row, onChange);
        DKSettingsOnReload(row, ^(AWESettingItemModel *item) {
            item.title = [catalog titleForEntry:entry] ?: entry.identifier;
        });
        [rows addObject:row];
    }
    return rows;
}

#pragma mark - 重命名

// 一项一个输入框，留空即恢复首次原文；分区与主页面的分组一致。
static void DKCatalogOpenRename(NSArray<DKCatalog *> *catalogs, UIViewController *presenter, NSString *emptyMessage) {
    NSMutableArray<AWESettingSectionModel *> *sections = [NSMutableArray array];
    for (DKCatalog *catalog in catalogs) {
        [catalog.groups enumerateObjectsUsingBlock:^(DKCatalogGroup *group, NSUInteger index, __unused BOOL *stop) {
            NSMutableArray<AWESettingItemModel *> *rows = [NSMutableArray array];
            for (DKCatalogEntry *entry in [catalog entriesInGroup:index]) {
                NSString *title = [catalog titleForEntry:entry];
                NSString *placeholder = entry.raw ?: title ?: entry.identifier;
                AWESettingItemModel *row = DKMakeTextInputWithPrompt([catalog nameKeyForIdentifier:entry.identifier],
                    title ?: placeholder, placeholder, kDKCatalogNameMaxWidth, @"留空后恢复抖音默认名称。", @"默认", @"恢复默认");
                DKCatalogSetIcon(row, group.icon);
                DKSettingsOnReload(row, ^(AWESettingItemModel *item) {
                    item.title = [catalog titleForEntry:entry] ?: placeholder;
                });
                [rows addObject:row];
            }
            if (rows.count) [sections addObject:DKSettingsMakeSection(DKCatalogGroupTitle(group), nil, rows)];
        }];
    }
    if (!sections.count) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"尚未收录类型" message:emptyMessage
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
        return;
    }
    DKSettingsPushNotedSections(presenter, @"重命名已收录类型",
        @"这里只改显示名称，不影响显示 / 隐藏 / 移除的档位；名称会跟随备份恢复。", sections);
}

AWESettingItemModel *DKCatalogRenameItem(NSString *key, NSArray<DKCatalog *> *catalogs, NSString *info,
                                         NSString *emptyMessage) {
    NSArray<DKCatalog *> *targets = [catalogs copy];
    NSString *message = [emptyMessage copy];
    AWESettingItemModel *item = DKMakeAction(key, @"重命名已收录类型", nil,
        ^(__unused AWESettingItemModel *row, UIViewController *presenter) {
            DKCatalogOpenRename(targets, presenter, message);
        });
    DKSettingsWithInfo(item, info);
    DKCatalogSetIcon(item, @"ic_pensketch_outlined_20");
    return item;
}

#pragma mark - 落盘值

NSArray<DKSettingsValue *> *DKCatalogValues(DKCatalog *catalog) {
    NSMutableArray<DKSettingsValue *> *values = [NSMutableArray arrayWithObjects:
        [DKSettingsValue integerMapWithPrefix:catalog.modePrefix minimum:0 maximum:2],
        [DKSettingsValue stringMapWithPrefix:catalog.namePrefix maxWidth:kDKCatalogNameMaxWidth], nil];
    for (NSString *key in catalog.legacyKeys) {
        [values addObject:[DKSettingsValue integerWithKey:key minimum:0 maximum:2]];
    }
    return values;
}

static NSInteger DKCatalogModeValue(id value) {
    NSInteger mode = [value isKindOfClass:NSNumber.class] ? [value integerValue] : 0;
    return mode == 1 || mode == 2 ? mode : 0;
}

NSArray<NSString *> *DKCatalogDescribeValues(NSArray *values, NSUInteger offset, DKCatalog *catalog,
                                             NSUInteger *adjusted) {
    NSArray<NSString *> *options = DKCatalogModeOptions();
    NSDictionary *modes = offset < values.count && [values[offset] isKindOfClass:NSDictionary.class] ? values[offset] : @{};
    NSDictionary *names = offset + 1 < values.count && [values[offset + 1] isKindOfClass:NSDictionary.class]
        ? values[offset + 1] : @{};
    NSMutableDictionary<NSString *, id> *legacy = [NSMutableDictionary dictionary];
    [catalog.legacyKeys enumerateObjectsUsingBlock:^(NSString *key, NSUInteger index, __unused BOOL *stop) {
        NSUInteger position = offset + 2 + index;
        if (position < values.count) legacy[key] = values[position];
    }];

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSMutableSet<NSString *> *described = [NSMutableSet set];
    NSUInteger count = 0;
    for (DKCatalogEntry *entry in catalog.entries) {
        NSString *key = [catalog modeKeyForEntry:entry];
        NSString *suffix = [key hasPrefix:catalog.modePrefix] ? [key substringFromIndex:catalog.modePrefix.length] : nil;
        [described addObject:key];
        NSInteger mode = DKCatalogModeValue(suffix ? modes[suffix] : legacy[key]);
        if (!mode) continue;
        [parts addObject:[NSString stringWithFormat:@"%@：%@", [catalog titleForEntry:entry] ?: entry.identifier, options[mode]]];
        count++;
    }
    for (NSString *key in catalog.legacyKeys) {
        NSInteger mode = DKCatalogModeValue(legacy[key]);
        if (!mode || [described containsObject:key]) continue;
        [parts addObject:[NSString stringWithFormat:@"%@：%@", [catalog legacyTitleForKey:key], options[mode]]];
        count++;
    }
    NSUInteger unrecorded = 0;
    for (NSString *suffix in modes) {
        if (DKCatalogModeValue(modes[suffix]) && ![described containsObject:[catalog.modePrefix stringByAppendingString:suffix]]) {
            unrecorded++;
        }
    }
    if (unrecorded) [parts addObject:[NSString stringWithFormat:@"未收录 %lu 项", (unsigned long)unrecorded]];
    if (names.count) [parts addObject:[NSString stringWithFormat:@"改名 %lu 项", (unsigned long)names.count]];
    if (adjusted) *adjusted = count + unrecorded;
    return parts;
}
