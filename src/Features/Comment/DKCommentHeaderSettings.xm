// DKCommentHeaderSettings.xm — 评论区顶部标签与分页的设置子页：两组「移除全部」开关、已收录类型与自定义名称。
#import "DKCommentHeaderCatalog.h"
#import "DKCatalogSettings.h"
#import "DKKeys.h"

static NSString *DKCommentHeaderMasterTitle(DKCommentHeaderCatalogKind kind) {
    return kind == DKCommentHeaderCatalogTopTags ? @"移除全部顶部标签" : @"移除全部分页";
}

static NSString *DKCommentHeaderMasterInfo(DKCommentHeaderCatalogKind kind) {
    if (kind == DKCommentHeaderCatalogTopTags) {
        return @"移除评论区顶部的整个业务标签区域，包含尚未收录的标签；保留评论数量和关闭、放大按钮。"
            @"开启后本组各项锁定为「移除」并暂停收录，关闭后恢复各项原选择。更改后重新打开评论区生效。";
    }
    return @"保留基础「评论」页，移除其余业务分页，包含尚未收录的分页。"
        @"开启后本组各项锁定为「移除」并暂停收录，关闭后恢复各项原选择。更改后重新打开评论区生效。";
}

static NSString *DKCommentHeaderRowInfo(DKCommentHeaderCatalogKind kind) {
    if (kind == DKCommentHeaderCatalogTopTags) {
        return @"显示：按抖音原样显示；隐藏：保留位置与点击；移除：收拢占位并禁用入口，"
            @"当前标签被移除时评论数量与放大、关闭按钮同行。更改后重新打开评论区生效。";
    }
    return @"显示：按抖音原样显示；隐藏：保留分页位置与点击；移除：不再出现该分页。更改后重新打开评论区生效。";
}

// 一组的落盘值：「移除全部」开关在前，目录值（DKCatalogValues）在后。
static NSArray<DKSettingsValue *> *DKCommentHeaderGroupValues(DKCommentHeaderCatalogKind kind) {
    NSMutableArray<DKSettingsValue *> *values = [NSMutableArray arrayWithObject:
        [DKSettingsValue boolWithKey:DKCommentHeaderCatalogMasterKey(kind)]];
    [values addObjectsFromArray:DKCatalogValues(DKCommentHeaderCatalogOf(kind))];
    return values;
}

// 描述 values[offset] 起的一组；返回 nil 表示该组全部按原样显示。
static NSString *DKCommentHeaderGroupDescription(DKCommentHeaderCatalogKind kind, NSArray *values, NSUInteger offset,
                                                 BOOL brief) {
    DKCatalog *catalog = DKCommentHeaderCatalogOf(kind);
    NSString *title = catalog.groups.firstObject.title;
    BOOL removeAll = offset < values.count && [values[offset] isKindOfClass:NSNumber.class] && [values[offset] boolValue];
    NSUInteger adjusted = 0;
    NSArray<NSString *> *parts = DKCatalogDescribeValues(values, offset + 1, catalog, &adjusted);
    if (removeAll) return [NSString stringWithFormat:@"%@全部移除", title];
    if (brief) return adjusted ? [NSString stringWithFormat:@"%@独立调整 %lu 项", title, (unsigned long)adjusted] : nil;
    return parts.count ? [NSString stringWithFormat:@"%@：%@", title, [parts componentsJoinedByString:@"、"]] : nil;
}

static NSString *DKCommentHeaderDescription(NSArray *values, BOOL brief) {
    NSUInteger tabsOffset = DKCommentHeaderGroupValues(DKCommentHeaderCatalogTopTags).count;
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    NSString *top = DKCommentHeaderGroupDescription(DKCommentHeaderCatalogTopTags, values, 0, brief);
    NSString *tabs = DKCommentHeaderGroupDescription(DKCommentHeaderCatalogTabs, values, tabsOffset, brief);
    if (top) [groups addObject:top];
    if (tabs) [groups addObject:tabs];
    return groups.count ? [groups componentsJoinedByString:brief ? @" · " : @"；"] : @"全部显示";
}

// 一组的分区：「移除全部」开关在前，已收录类型在后；total 累加已收录项数。
static AWESettingSectionModel *DKCommentHeaderGroupSection(DKCommentHeaderCatalogKind kind, NSUInteger *total) {
    DKCatalog *catalog = DKCommentHeaderCatalogOf(kind);
    AWESettingItemModel *master = DKMakeSwitch(DKCommentHeaderCatalogMasterKey(kind), DKCommentHeaderMasterTitle(kind),
                                               DKCommentHeaderMasterInfo(kind));
    master.svgIconImageName = @"ic_eyeslash_outlined_20";
    DKSettingsOnChange(master, ^{ DKCommentHeaderCatalogDidChange(); });
    NSArray<AWESettingItemModel *> *rows = DKCatalogModeRows(catalog, 0, DKCommentHeaderRowInfo(kind),
        ^{ DKCommentHeaderCatalogDidChange(); });
    *total += rows.count;
    return DKSettingsMakeSection(DKCatalogGroupTitle(catalog.groups.firstObject), nil,
                                 [@[ master ] arrayByAddingObjectsFromArray:rows]);
}

static void DKCommentHeaderOpen(UIViewController *presenter) {
    NSUInteger total = 0;
    NSMutableArray<AWESettingSectionModel *> *sections = [NSMutableArray arrayWithObjects:
        DKCommentHeaderGroupSection(DKCommentHeaderCatalogTopTags, &total),
        DKCommentHeaderGroupSection(DKCommentHeaderCatalogTabs, &total), nil];
    if (total) {
        AWESettingItemModel *rename = DKCatalogRenameItem(DKKeyCommentHeaderRenamePage,
            @[ DKCommentHeaderCatalogOf(DKCommentHeaderCatalogTopTags), DKCommentHeaderCatalogOf(DKCommentHeaderCatalogTabs) ],
            @"给不直观的类型起一个自己看得懂的名字，例如把「TapTap - 发现好游戏」改成「游戏标签」。",
            @"先打开带有顶部标签或业务分页的评论区，再回来命名。");
        [sections addObject:DKSettingsMakeSection(@"名称", nil, @[ rename ])];
    }
    NSString *note = @"打开评论区时自动收录遇到的顶部标签与业务分页；未遇到的类型不会出现在列表中。"
        @"开启「移除全部」时本组一起移除并暂停收录，关闭后按各项原选择处理。";
    if (!total) note = [@"尚未收录类型，先打开带有顶部标签或业务分页的评论区，再回到这里配置。\n" stringByAppendingString:note];
    DKSettingsPushNotedSections(presenter, @"顶部标签与分页", note, sections);
}

%ctor {
    DKSettingsRegister(DKKeyCommentHeaderPage, ^{
        AWESettingItemModel *item = DKMakeAction(DKKeyCommentHeaderPage, @"顶部标签与分页", nil,
            ^(__unused AWESettingItemModel *row, UIViewController *presenter) { DKCommentHeaderOpen(presenter); });
        NSArray<DKSettingsValue *> *values = [DKCommentHeaderGroupValues(DKCommentHeaderCatalogTopTags)
            arrayByAddingObjectsFromArray:DKCommentHeaderGroupValues(DKCommentHeaderCatalogTabs)];
        DKSettingsWithValues(item, values, ^NSString *(NSArray *stored, BOOL brief) {
            return DKCommentHeaderDescription(stored, brief);
        });
        return DKSettingsOnChange(item, ^{ DKCommentHeaderCatalogDidChange(); });
    });
}
