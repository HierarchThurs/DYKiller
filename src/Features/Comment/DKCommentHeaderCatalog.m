// DKCommentHeaderCatalog.m — 评论区顶部标签与分页目录：单项键映射、档位、收录与顶部标签生效状态缓存。

#import "DKCommentHeaderCatalog.h"
#import "DKKeys.h"

const NSUInteger DKCommentBaseTab = 1;

DKCatalog *DKCommentHeaderCatalogOf(DKCommentHeaderCatalogKind kind) {
    static DKCatalog *catalogs[2];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalogs[DKCommentHeaderCatalogTopTags] = [[DKCatalog alloc] initWithStorageKey:DKKeyCommentTopTagCatalog
            modePrefix:DKKeyCommentTopTagModePrefix namePrefix:DKKeyCommentTopTagNamePrefix
            legacyTitles:@[
                @[ DKKeyCommentSearchAnchorMode, @"大家都在搜" ], @[ DKKeyCommentLunaAnchorMode, @"去汽水听" ],
                @[ DKKeyCommentLocationMode, @"地点信息" ], @[ DKKeyCommentGameAnchorMode, @"游戏标签" ],
                @[ DKKeyCommentSeriesAnchorMode, @"观看完整合集" ], @[ DKKeyCommentDramaAnchorMode, @"电视剧" ],
            ]
            groups:@[ [DKCatalogGroup groupWithTitle:@"顶部标签" icon:@"ic_tag_outlined_20"] ]
            genericTitles:nil];
        catalogs[DKCommentHeaderCatalogTabs] = [[DKCatalog alloc] initWithStorageKey:DKKeyCommentTabCatalog
            modePrefix:DKKeyCommentTabModePrefix namePrefix:DKKeyCommentTabNamePrefix
            legacyTitles:@[
                @[ DKKeyCommentAIParseMode, @"评论区AI解析" ], @[ DKKeyCommentPlayerDiscussionMode, @"玩家讨论" ],
                @[ DKKeyCommentStoreReviewMode, @"门店评价" ], @[ DKKeyCommentDramaReviewMode, @"剧集评价" ],
            ]
            groups:@[ [DKCatalogGroup groupWithTitle:@"分页" icon:@"ic_module_outlined_20"] ]
            genericTitles:nil];
    });
    return catalogs[kind == DKCommentHeaderCatalogTopTags ? DKCommentHeaderCatalogTopTags : DKCommentHeaderCatalogTabs];
}

NSString *DKCommentHeaderCatalogMasterKey(DKCommentHeaderCatalogKind kind) {
    return kind == DKCommentHeaderCatalogTopTags ? DKKeyCommentRemoveAllTopTags : DKKeyCommentRemoveAllTabs;
}

// 身份 → 单项键。顶部标签的身份为专属业务视图类名或通用模板业务名，分页的身份为 tab 值。
static NSString *DKCommentHeaderLegacyKey(DKCommentHeaderCatalogKind kind, NSString *identifier) {
    static NSDictionary<NSString *, NSString *> *topTags, *tabs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        topTags = @{
            @"AWECommentSearchAnchorView": DKKeyCommentSearchAnchorMode,
            @"AWECommentGuideLunaAnchorView": DKKeyCommentLunaAnchorMode,
            @"AWEPOIEntryAnchorView": DKKeyCommentLocationMode,
            @"AWEShowPlayletCommentHeaderView": DKKeyCommentSeriesAnchorMode,
            @"poi_poi": DKKeyCommentLocationMode,
            @"game_pad": DKKeyCommentGameAnchorMode,
            @"entertainment_ysz": DKKeyCommentDramaAnchorMode,
        };
        tabs = @{
            @"16": DKKeyCommentAIParseMode,
            @"14": DKKeyCommentPlayerDiscussionMode,
            @"8": DKKeyCommentStoreReviewMode,
            @"15": DKKeyCommentDramaReviewMode,
        };
    });
    if (!identifier) return nil;
    return kind == DKCommentHeaderCatalogTopTags ? topTags[identifier] : tabs[identifier];
}

NSString *DKCommentTabIdentifier(NSUInteger tab) {
    if (tab == NSNotFound || tab == DKCommentBaseTab) return nil;
    return [NSString stringWithFormat:@"%lu", (unsigned long)tab];
}

NSString *DKCommentTabTitle(id title) {
    if (![title isKindOfClass:NSString.class]) return nil;
    NSString *text = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRange space = [text rangeOfString:@" " options:NSBackwardsSearch];
    if (space.location == NSNotFound) return text;
    static NSCharacterSet *countCharacters;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        countCharacters = [NSCharacterSet characterSetWithCharactersInString:@"0123456789.,+万亿wWkK"];
    });
    NSString *tail = [text substringFromIndex:NSMaxRange(space)];
    BOOL isCount = tail.length && [NSCharacterSet.decimalDigitCharacterSet characterIsMember:[tail characterAtIndex:0]]
        && [tail rangeOfCharacterFromSet:countCharacters.invertedSet].location == NSNotFound;
    if (!isCount) return text;
    return [[text substringToIndex:space.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

#pragma mark - 档位与登记

DKDisplayMode DKCommentHeaderItemMode(DKCommentHeaderCatalogKind kind, NSString *identifier) {
    if (!identifier.length) return DKDisplayModeShow;
    if (DKPrefBool(DKCommentHeaderCatalogMasterKey(kind))) return DKDisplayModeRemove;
    NSString *key = [DKCommentHeaderCatalogOf(kind) modeKeyForIdentifier:identifier
                                                                    legacy:DKCommentHeaderLegacyKey(kind, identifier)];
    return key ? DKPrefDisplayMode(key) : DKDisplayModeShow;
}

BOOL DKCommentHeaderRecord(DKCommentHeaderCatalogKind kind, NSString *identifier, NSString *(^raw)(DKCatalog *catalog)) {
    if (!NSThread.isMainThread || DKPrefBool(DKCommentHeaderCatalogMasterKey(kind))) return NO;
    DKCatalog *catalog = DKCommentHeaderCatalogOf(kind);
    if ([catalog containsIdentifier:identifier] || ![catalog isValidIdentifier:identifier]) return YES;
    DKCatalogRecordResult result = [catalog recordIdentifier:identifier raw:raw ? raw(catalog) : nil
        legacy:DKCommentHeaderLegacyKey(kind, identifier) group:0 admit:nil];
    return result == DKCatalogRecordSettled;
}

// -1 未计算；0 / 1 为逐项档位是否存在非显示。只在主线程读写。
static NSInteger gDKCommentTopTagsAdjusted = -1;

BOOL DKCommentTopTagsActive(void) {
    if (DKPrefBool(DKKeyCommentRemoveAllTopTags)) return YES;
    if (gDKCommentTopTagsAdjusted < 0) {
        gDKCommentTopTagsAdjusted = [DKCommentHeaderCatalogOf(DKCommentHeaderCatalogTopTags) hasAdjustedMode] ? 1 : 0;
    }
    return gDKCommentTopTagsAdjusted == 1;
}

void DKCommentHeaderCatalogDidChange(void) {
    gDKCommentTopTagsAdjusted = -1;
}

#pragma mark - 诊断

NSString *DKCommentHeaderCatalogTitle(DKCommentHeaderCatalogKind kind, NSString *identifier) {
    if (!identifier.length) return nil;
    return [DKCommentHeaderCatalogOf(kind) titleForIdentifier:identifier legacy:DKCommentHeaderLegacyKey(kind, identifier)];
}

static void DKCommentHeaderAppendCatalogStatus(DKCommentHeaderCatalogKind kind, NSMutableString *text) {
    DKCatalog *catalog = DKCommentHeaderCatalogOf(kind);
    [text appendFormat:@"%@目录：移除全部=%@ 已收录=%lu\n", catalog.groups.firstObject.title,
        DKPrefBool(DKCommentHeaderCatalogMasterKey(kind)) ? @"开" : @"关", (unsigned long)catalog.entries.count];
    [catalog appendStatusTo:text];
}

void DKCommentHeaderCatalogAppendStatus(NSMutableString *text) {
    DKCommentHeaderAppendCatalogStatus(DKCommentHeaderCatalogTopTags, text);
    DKCommentHeaderAppendCatalogStatus(DKCommentHeaderCatalogTabs, text);
}
