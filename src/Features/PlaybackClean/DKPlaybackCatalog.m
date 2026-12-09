// DKPlaybackCatalog.m — 播放页类型目录的行身份识别、区域档位与收录。
#import "DKPlaybackCatalog.h"
#import "DKPlaybackCleanRules.h"
#import "DKElementRowHiding.h"
#import "DouyinHeaders.h"
#import "DKKeys.h"
#import <objc/runtime.h>

@interface DKPlaybackRowType : NSObject
@property (nonatomic, weak) id element;
@property (nonatomic, weak) id data;
@property (nonatomic) DKPlaybackCatalogKind kind;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *legacy;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *rawTitle;
@property (nonatomic) NSUInteger group;
@property (nonatomic) BOOL recorded;
@end
@implementation DKPlaybackRowType
@end

// 栈级分类缓存：记住判定过的控制器，容器身份变化时重算。
@interface DKPlaybackStackKind : NSObject
@property (nonatomic, weak) UIViewController *controller;
@property (nonatomic) BOOL bottom;
@end
@implementation DKPlaybackStackKind
@end

static char kDKPlaybackRowTypeKey;
static char kDKPlaybackRowKindKey;
static char kDKPlaybackStackKindKey;

static id DKPlaybackValue(id object, NSString *key) {
    if (!object) return nil;
    @try { return [object valueForKey:key]; }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *DKPlaybackString(id object, NSString *key) {
    id value = DKPlaybackValue(object, key);
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
}

// 模板底栏的业务名分散在 name / title.text / mainContent.text 三处，需按顺序尝试。
static NSString *DKPlaybackDeepString(id object, NSArray<NSString *> *path) {
    id current = object;
    for (NSString *key in path) {
        current = DKPlaybackValue(current, key);
        if (!current) return nil;
    }
    return [current isKindOfClass:NSString.class]
        ? [current stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
}

#pragma mark - 目录

DKCatalog *DKPlaybackCatalogOf(DKPlaybackCatalogKind kind) {
    static DKCatalog *catalogs[2];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // 只表示内容类型的标题不足以区分锚点与栏目，登记时补上描述。
        NSSet<NSString *> *generic = [NSSet setWithArray:@[ @"视频", @"图文", @"直播", @"文章", @"长文章", @"音频", @"合集",
            @"热点", @"相关搜索", @"相关视频" ]];
        catalogs[DKPlaybackCatalogAnchors] = [[DKCatalog alloc] initWithStorageKey:DKKeyPlaybackAnchorCatalog
            modePrefix:DKKeyPlaybackAnchorModePrefix namePrefix:DKKeyPlaybackAnchorNamePrefix
            legacyTitles:@[
                @[ DKKeyPlaybackGameTagMode, @"游戏标签" ], @[ DKKeyPlaybackMusicAnchorMode, @"汽水音乐" ],
                @[ DKKeyPlaybackPropEffectMode, @"拍同款" ], @[ DKKeyPlaybackJianyingMode, @"剪映标签" ],
                @[ DKKeyPlaybackPaidContentMode, @"付费内容" ], @[ DKKeyPlaybackLocationMode, @"地理定位" ],
            ]
            groups:@[
                [DKCatalogGroup groupWithTitle:@"抖音标签" icon:@"ic_tag_outlined_20"],
                [DKCatalogGroup groupWithTitle:@"广告卡片" icon:@"ic_ad_outlined_20"],
            ]
            genericTitles:generic];
        catalogs[DKPlaybackCatalogBottomBars] = [[DKCatalog alloc] initWithStorageKey:DKKeyPlaybackBottomBarCatalog
            modePrefix:DKKeyPlaybackBottomBarModePrefix namePrefix:DKKeyPlaybackBottomBarNamePrefix
            legacyTitles:@[
                @[ DKKeyPlaybackRelatedSearchMode, @"相关搜索" ], @[ DKKeyPlaybackRelatedVideoMode, @"相关视频" ],
                @[ DKKeyPlaybackVideoCollectionMode, @"视频合集" ], @[ DKKeyPlaybackHotspotMode, @"热点" ],
                @[ DKKeyPlaybackAppDownloadMode, @"应用下载引导" ],
            ]
            groups:@[ [DKCatalogGroup groupWithTitle:@"" icon:@"ic_collection_outlined_20"] ]
            genericTitles:generic];
    });
    return catalogs[kind == DKPlaybackCatalogAnchors ? DKPlaybackCatalogAnchors : DKPlaybackCatalogBottomBars];
}

NSString *DKPlaybackCatalogMasterKey(DKPlaybackCatalogKind kind) {
    return kind == DKPlaybackCatalogAnchors ? DKKeyPlaybackAllAnchorsMode : DKKeyPlaybackAllBottomBarsMode;
}

// 昵称上方的非锚点卡片：按元素类识别，身份用类名、名称用固定语义名。
static NSDictionary *DKPlaybackCardTypeForElement(id element) {
    static NSArray<NSDictionary *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = @[ @{ @"class": @"AWEPlayInteractionLearnMoreLynxTopElement", @"name": @"推广卡片" } ];
    });
    for (NSDictionary *type in types) {
        Class cls = NSClassFromString(type[@"class"]);
        if (cls && [element isKindOfClass:cls]) return type;
    }
    return nil;
}

#pragma mark - 行身份

static UIView *DKPlaybackAnchorIn(UIView *view, NSUInteger depth) {
    if ([view isKindOfClass:NSClassFromString(@"AWEFeedTemplateAnchorViewV2")]) return view;
    if (!depth) return nil;
    for (UIView *child in view.subviews) {
        UIView *found = DKPlaybackAnchorIn(child, depth - 1);
        if (found) return found;
    }
    return nil;
}

// 栈级缓存：命中正向时只比对容器身份，命中负向时只确认控制器仍拥有该栈，都不再沿响应链找控制器。
BOOL DKPlaybackCatalogStackIsBottom(UIView *stack) {
    if (![stack isKindOfClass:NSClassFromString(@"AWEElementStackView")]) return NO;
    DKPlaybackStackKind *cached = objc_getAssociatedObject(stack, &kDKPlaybackStackKindKey);
    AWEPlayInteractionViewController *controller = (id)cached.controller;
    if (cached && controller) {
        if (cached.bottom) {
            if (controller.bottomContainerView == stack) return YES;
        } else if ([stack isDescendantOfView:controller.viewIfLoaded]) {
            return NO;
        }
    }
    controller = (id)DKPlayInteractionControllerForView(stack);
    DKPlaybackStackKind *kind = [DKPlaybackStackKind new];
    kind.controller = controller;
    kind.bottom = controller && controller.bottomContainerView == stack;
    objc_setAssociatedObject(stack, &kDKPlaybackStackKindKey, kind, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return kind.bottom;
}

static BOOL DKPlaybackKindForRow(UIView *row, DKPlaybackCatalogKind *kind) {
    if (!DKCleanRowElement(row)) return NO;
    NSNumber *cached = objc_getAssociatedObject(row, &kDKPlaybackRowKindKey);
    if (cached) {
        *kind = (DKPlaybackCatalogKind)(cached.unsignedIntegerValue - 1);
        return YES;
    }
    DKPlaybackCatalogKind found;
    if (DKCleanIsAnchorRow(row) || DKPlaybackCardTypeForElement(DKCleanRowElement(row))) {
        found = DKPlaybackCatalogAnchors;
    } else if (DKPlaybackCatalogStackIsBottom(row.superview)) {
        found = DKPlaybackCatalogBottomBars;
    } else {
        return NO;
    }
    objc_setAssociatedObject(row, &kDKPlaybackRowKindKey, @(found + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    *kind = found;
    return YES;
}

static NSString *DKPlaybackBottomIdentifier(id element) {
    NSString *identifier = DKPlaybackString(element, @"identifier");
    if (identifier.length) return identifier;
    return element ? NSStringFromClass([element class]) : nil;
}

static NSString *DKPlaybackAnchorRawTitle(id info, NSString *identifier) {
    NSString *title = DKPlaybackDeepString(info, @[ @"titleModel", @"content" ]);
    NSString *desc = DKPlaybackDeepString(info, @[ @"descModel", @"content" ]);
    return [DKPlaybackCatalogOf(DKPlaybackCatalogAnchors) rawTitleWithTitle:title detail:desc identifier:identifier];
}

static NSString *DKPlaybackBottomRawTitle(id element, NSString *identifier) {
    if (![element isKindOfClass:NSClassFromString(@"AWETemplateNewBottomElement")]) return nil;
    id manager = DKPlaybackValue(element, @"providerManager");
    id provider = DKPlaybackValue(manager, @"currentProvider");
    id bar = DKPlaybackValue(provider, @"barModel");
    NSString *title = DKPlaybackString(bar, @"name");
    if (!title.length) title = DKPlaybackDeepString(bar, @[ @"title", @"text" ]);
    NSString *desc = DKPlaybackDeepString(bar, @[ @"mainContent", @"text" ]);
    return [DKPlaybackCatalogOf(DKPlaybackCatalogBottomBars) rawTitleWithTitle:title detail:desc identifier:identifier];
}

// 行随作品复用；数据对象改变或内容更新 Hook 到达时重建一次身份信息。
static DKPlaybackRowType *DKPlaybackTypeForRow(UIView *row, DKPlaybackCatalogKind kind) {
    id element = DKCleanRowElement(row);
    id data = DKPlaybackValue(element, @"data");
    DKPlaybackRowType *cached = objc_getAssociatedObject(row, &kDKPlaybackRowTypeKey);
    if (cached && cached.kind == kind && cached.element == element && cached.data == data) return cached;

    DKCatalog *catalog = DKPlaybackCatalogOf(kind);
    NSString *identifier = nil, *rawTitle = nil;
    NSUInteger group = DKPlaybackCatalogGroupLabel;
    if (kind == DKPlaybackCatalogAnchors) {
        NSDictionary *card = DKPlaybackCardTypeForElement(element);
        if (card) {
            identifier = NSStringFromClass([element class]);
            rawTitle = [catalog rawTitleWithTitle:card[@"name"] detail:nil identifier:identifier];
            group = DKPlaybackCatalogGroupCard;
        }
    }
    if (kind == DKPlaybackCatalogAnchors && !identifier.length) {
        id info = DKPlaybackValue(DKPlaybackAnchorIn(row, 4), @"templateAnchorInfo");
        NSString *name = DKPlaybackString(info, @"name");
        if (!name.length) return nil;
        identifier = name;
        rawTitle = DKPlaybackAnchorRawTitle(info, identifier);
        if ([name isEqualToString:@"openplatform_anchor"]) {
            NSData *bytes = [DKPlaybackString(info, @"extra") dataUsingEncoding:NSUTF8StringEncoding];
            id extra = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL] : nil;
            id base = [extra isKindOfClass:NSDictionary.class] ? extra[@"base"] : nil;
            NSString *client = DKPlaybackString(base, @"client_key");
            if (!client.length) {
                [catalog rejectIdentifier:name reason:@"开放平台锚点缺少 client_key"];
                return nil;
            }
            identifier = [name stringByAppendingFormat:@":%@", client];
            NSString *app = DKPlaybackString(base, @"app_name");
            rawTitle = app.length ? [catalog rawTitleWithTitle:app detail:nil identifier:identifier]
                                  : DKPlaybackAnchorRawTitle(info, identifier);
        }
    } else if (kind == DKPlaybackCatalogBottomBars) {
        identifier = DKPlaybackBottomIdentifier(element);
        rawTitle = DKPlaybackBottomRawTitle(element, identifier);
    }
    if (![catalog isValidIdentifier:identifier]) return nil;

    NSString *legacy = DKCleanKeyForRow(row);
    DKPlaybackRowType *type = [DKPlaybackRowType new];
    type.element = element;
    type.data = data;
    type.kind = kind;
    type.identifier = identifier;
    type.legacy = legacy;
    type.key = [catalog modeKeyForIdentifier:identifier legacy:legacy];
    type.rawTitle = rawTitle;
    type.group = group;
    objc_setAssociatedObject(row, &kDKPlaybackRowTypeKey, type, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return type;
}

#pragma mark - 档位

BOOL DKPlaybackCatalogRowMode(UIView *row, DKDisplayMode *mode) {
    DKPlaybackCatalogKind kind;
    if (!DKPlaybackKindForRow(row, &kind)) return NO;
    *mode = DKPrefDisplayMode(DKPlaybackCatalogMasterKey(kind));
    if (*mode != DKDisplayModeShow) return YES;
    DKPlaybackRowType *type = DKPlaybackTypeForRow(row, kind);
    *mode = type ? DKPrefDisplayMode(type.key) : DKDisplayModeShow;
    return YES;
}

#pragma mark - 登记

// 作品正在展示、非预加载、行未被宿主隐藏，且交互页可见并与窗口相交。
static BOOL DKPlaybackRowOnScreen(UIView *row) {
    AWEPlayInteractionViewController *controller = (id)DKPlayInteractionControllerForView(row);
    if (!controller.isDisplaying || controller.isPreload || DKElementRowHostHidden(row)) return NO;
    UIView *root = controller.viewIfLoaded;
    if (root.hidden || root.alpha < 0.01) return NO;
    return CGRectIntersectsRect([root convertRect:root.bounds toView:row.window], row.window.bounds);
}

void DKPlaybackCatalogRecordRow(UIView *row) {
    DKPlaybackCatalogKind kind;
    if (!row.window || !DKPlaybackKindForRow(row, &kind)
        || DKPrefDisplayMode(DKPlaybackCatalogMasterKey(kind)) != DKDisplayModeShow) return;
    DKPlaybackRowType *type = DKPlaybackTypeForRow(row, kind);
    if (!type || type.recorded) return;
    DKCatalogRecordResult result = [DKPlaybackCatalogOf(kind) recordIdentifier:type.identifier raw:type.rawTitle
        legacy:type.legacy group:type.group admit:^BOOL { return DKPlaybackRowOnScreen(row); }];
    type.recorded = result == DKCatalogRecordSettled;
}

void DKPlaybackCatalogRecordController(UIViewController *controller) {
    for (NSString *name in @[ @"leftContainerView", @"bottomContainerView" ]) {
        id stack = DKPlaybackValue(controller, name);
        if (![stack isKindOfClass:UIStackView.class]) continue;
        for (UIView *row in ((UIStackView *)stack).arrangedSubviews) DKPlaybackCatalogRecordRow(row);
    }
}

#pragma mark - 诊断

NSString *DKPlaybackCatalogStatus(void) {
    NSMutableString *text = [NSMutableString string];
    for (DKPlaybackCatalogKind kind = DKPlaybackCatalogAnchors; kind <= DKPlaybackCatalogBottomBars; kind++) {
        DKCatalog *catalog = DKPlaybackCatalogOf(kind);
        [text appendFormat:@"%@：统一档位=%ld 目录=%lu\n", kind == DKPlaybackCatalogAnchors ? @"昵称上方标签" : @"底部相关栏目",
            (long)DKPrefDisplayMode(DKPlaybackCatalogMasterKey(kind)), (unsigned long)catalog.entries.count];
        [catalog appendStatusTo:text];
    }
    return text;
}
