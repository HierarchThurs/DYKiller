// DKCatalog.m — 动态类型目录的落盘、身份编码、旧设置键映射、档位键、名称与登记。

#import "DKCatalog.h"
#import "DKSettingsValue.h"

static const NSUInteger kDKCatalogLimit = 512;
static const NSUInteger kDKCatalogEncodedIDMaxLength = 128;
static const NSUInteger kDKCatalogTitleMaxLength = 24;
static const NSUInteger kDKCatalogRejectedLimit = 32;

@implementation DKCatalogGroup

- (instancetype)initWithTitle:(NSString *)title icon:(NSString *)icon {
    if ((self = [super init])) {
        _title = [title copy] ?: @"";
        _icon = [icon copy] ?: @"";
    }
    return self;
}

+ (instancetype)groupWithTitle:(NSString *)title icon:(NSString *)icon {
    return [[self alloc] initWithTitle:title icon:icon];
}

@end

@implementation DKCatalogEntry

- (instancetype)initWithIdentifier:(NSString *)identifier raw:(NSString *)raw legacy:(NSString *)legacy group:(NSUInteger)group {
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _raw = raw.length ? [raw copy] : nil;
        _legacy = legacy.length ? [legacy copy] : nil;
        _group = group;
    }
    return self;
}

- (NSDictionary *)storedValue {
    NSMutableDictionary *value = [@{ @"id": _identifier, @"group": @(_group) } mutableCopy];
    if (_raw) value[@"raw"] = _raw;
    if (_legacy) value[@"legacy"] = _legacy;
    return value;
}

@end

static NSString *DKCatalogStringField(NSDictionary *entry, NSString *field) {
    id value = entry[field];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSString *DKCatalogEncodedID(NSString *identifier) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"];
    });
    return [identifier stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

static BOOL DKCatalogModeAdjusted(NSUserDefaults *defaults, NSString *key) {
    NSInteger mode = [defaults integerForKey:key];
    return mode == 1 || mode == 2;
}

@implementation DKCatalog {
    NSString *_storageKey;
    NSDictionary<NSString *, NSString *> *_legacyTitles;
    NSSet<NSString *> *_genericTitles;
    NSMutableArray<DKCatalogEntry *> *_entries;
    NSMutableDictionary<NSString *, DKCatalogEntry *> *_index;          // 身份 → 项（并入的身份指向同一项）
    NSMutableDictionary<NSString *, DKCatalogEntry *> *_legacyIndex;    // 旧设置键 → 首个持有该键的项
    NSMutableArray<NSDictionary *> *_rejected;
}

- (instancetype)initWithStorageKey:(NSString *)storageKey modePrefix:(NSString *)modePrefix namePrefix:(NSString *)namePrefix
                      legacyTitles:(NSArray<NSArray<NSString *> *> *)legacyTitles groups:(NSArray<DKCatalogGroup *> *)groups
                     genericTitles:(NSSet<NSString *> *)genericTitles {
    if ((self = [super init])) {
        _storageKey = [storageKey copy];
        _modePrefix = [modePrefix copy];
        _namePrefix = [namePrefix copy];
        NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:legacyTitles.count];
        NSMutableDictionary<NSString *, NSString *> *titles = [NSMutableDictionary dictionaryWithCapacity:legacyTitles.count];
        for (NSArray<NSString *> *pair in legacyTitles) {
            [keys addObject:pair[0]];
            titles[pair[0]] = pair[1];
        }
        _legacyKeys = [keys copy];
        _legacyTitles = [titles copy];
        _groups = groups.count ? [groups copy] : @[ [DKCatalogGroup groupWithTitle:@"" icon:@""] ];
        _genericTitles = [genericTitles copy] ?: [NSSet set];
    }
    return self;
}

#pragma mark - 目录

- (NSUInteger)validGroup:(id)group {
    NSUInteger value = [group isKindOfClass:NSNumber.class] ? [group unsignedIntegerValue] : 0;
    return value < _groups.count ? value : 0;
}

- (void)load {
    if (_entries) return;
    _entries = [NSMutableArray array];
    _index = [NSMutableDictionary dictionary];
    _legacyIndex = [NSMutableDictionary dictionary];
    _rejected = [NSMutableArray array];
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:_storageKey];
    if (![stored isKindOfClass:NSArray.class]) return;
    for (id value in stored) {
        if (_entries.count >= kDKCatalogLimit) break;
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSString *identifier = DKCatalogStringField(value, @"id");
        NSString *raw = DKCatalogStringField(value, @"raw") ?: DKCatalogStringField(value, @"title");
        NSString *legacy = DKCatalogStringField(value, @"legacy");
        if (![self isValidIdentifier:identifier] || _index[identifier]) continue;
        if (!raw.length && !legacy.length) continue;
        if (![_legacyKeys containsObject:legacy]) legacy = nil;
        DKCatalogEntry *entry = [[DKCatalogEntry alloc] initWithIdentifier:identifier raw:raw legacy:legacy
                                                                     group:[self validGroup:value[@"group"]]];
        [self insertEntry:entry];
    }
}

- (void)insertEntry:(DKCatalogEntry *)entry {
    [_entries addObject:entry];
    _index[entry.identifier] = entry;
    if (entry.legacy && !_legacyIndex[entry.legacy]) _legacyIndex[entry.legacy] = entry;
}

- (void)store {
    NSMutableArray<NSDictionary *> *values = [NSMutableArray arrayWithCapacity:_entries.count];
    for (DKCatalogEntry *entry in _entries) [values addObject:[entry storedValue]];
    [NSUserDefaults.standardUserDefaults setObject:values forKey:_storageKey];
}

- (NSArray<DKCatalogEntry *> *)entries {
    [self load];
    return [_entries copy];
}

- (NSArray<DKCatalogEntry *> *)entriesInGroup:(NSUInteger)group {
    [self load];
    NSMutableArray<DKCatalogEntry *> *entries = [NSMutableArray array];
    for (DKCatalogEntry *entry in _entries) {
        if (entry.group == group) [entries addObject:entry];
    }
    return entries;
}

- (NSString *)legacyTitleForKey:(NSString *)key {
    return key ? _legacyTitles[key] : nil;
}

- (BOOL)isValidIdentifier:(NSString *)identifier {
    return identifier.length && DKCatalogEncodedID(identifier).length <= kDKCatalogEncodedIDMaxLength;
}

- (BOOL)containsIdentifier:(NSString *)identifier {
    if (!identifier.length) return NO;
    [self load];
    return _index[identifier] != nil;
}

#pragma mark - 键

- (NSString *)modeKeyForIdentifier:(NSString *)identifier legacy:(NSString *)legacy {
    if (legacy.length) return legacy;
    if (![self isValidIdentifier:identifier]) return nil;
    return [_modePrefix stringByAppendingString:DKCatalogEncodedID(identifier)];
}

- (NSString *)modeKeyForEntry:(DKCatalogEntry *)entry {
    return entry.legacy ?: [_modePrefix stringByAppendingString:DKCatalogEncodedID(entry.identifier)];
}

- (BOOL)ownsModeKey:(NSString *)key {
    return key.length && ([key hasPrefix:_modePrefix] || [_legacyKeys containsObject:key]);
}

- (BOOL)hasAdjustedMode {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in _legacyKeys) {
        if (DKCatalogModeAdjusted(defaults, key)) return YES;
    }
    for (NSString *key in [defaults dk_keysWithPrefix:_modePrefix]) {
        if (DKCatalogModeAdjusted(defaults, key)) return YES;
    }
    return NO;
}

#pragma mark - 名称

- (NSString *)nameKeyForIdentifier:(NSString *)identifier {
    if (![self isValidIdentifier:identifier]) return nil;
    return [_namePrefix stringByAppendingString:DKCatalogEncodedID(identifier)];
}

- (NSString *)customNameForIdentifier:(NSString *)identifier {
    NSString *key = [self nameKeyForIdentifier:identifier];
    id value = key ? [NSUserDefaults.standardUserDefaults objectForKey:key] : nil;
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? text : nil;
}

- (NSString *)titleForEntry:(DKCatalogEntry *)entry {
    return [self customNameForIdentifier:entry.identifier] ?: [self legacyTitleForKey:entry.legacy] ?: entry.raw;
}

- (NSString *)titleForIdentifier:(NSString *)identifier legacy:(NSString *)legacy {
    if (!identifier.length) return nil;
    [self load];
    DKCatalogEntry *entry = _index[identifier];
    return entry ? [self titleForEntry:entry] : [self legacyTitleForKey:legacy];
}

- (NSString *)rawTitleWithTitle:(NSString *)title detail:(NSString *)detail identifier:(NSString *)identifier {
    [self load];
    BOOL duplicated = NO;
    if (title.length) {
        for (DKCatalogEntry *entry in _entries) {
            if (![entry.identifier isEqualToString:identifier] && [entry.raw isEqualToString:title]) {
                duplicated = YES;
                break;
            }
        }
    }
    NSString *text = title;
    if (!text.length) {
        text = detail;
    } else if ((duplicated || [_genericTitles containsObject:text]) && detail.length && ![detail isEqualToString:text]) {
        text = [text stringByAppendingFormat:@"｜%@", detail];
    }
    if (text.length > kDKCatalogTitleMaxLength) {
        NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, kDKCatalogTitleMaxLength)];
        text = [[text substringWithRange:range] stringByAppendingString:@"…"];
    }
    return text.length ? text : nil;
}

#pragma mark - 登记

- (DKCatalogRecordResult)recordIdentifier:(NSString *)identifier raw:(NSString *)raw legacy:(NSString *)legacy
                                    group:(NSUInteger)group admit:(BOOL (^)(void))admit {
    if (![self isValidIdentifier:identifier]) return DKCatalogRecordSettled;
    [self load];
    if (_index[identifier]) return DKCatalogRecordSettled;
    // 同一旧设置键只列一项：同一业务的多种身份并入首个已收录项。
    DKCatalogEntry *merged = legacy.length ? _legacyIndex[legacy] : nil;
    if (merged) {
        _index[identifier] = merged;
        return DKCatalogRecordSettled;
    }
    if (!raw.length && ![self legacyTitleForKey:legacy]) {
        [self rejectIdentifier:identifier reason:@"没有可用名称"];
        return DKCatalogRecordSettled;
    }
    if ((admit && !admit()) || _entries.count >= kDKCatalogLimit) return DKCatalogRecordDeferred;

    DKCatalogEntry *entry = [[DKCatalogEntry alloc] initWithIdentifier:identifier raw:raw legacy:legacy
                                                                 group:[self validGroup:@(group)]];
    [self insertEntry:entry];
    [self store];
    return DKCatalogRecordSettled;
}

- (void)rejectIdentifier:(NSString *)identifier reason:(NSString *)reason {
    [self load];
    for (NSDictionary *rejected in _rejected) {
        if ([rejected[@"id"] isEqual:identifier]) return;
    }
    if (_rejected.count >= kDKCatalogRejectedLimit) [_rejected removeObjectAtIndex:0];
    [_rejected addObject:@{ @"id": identifier ?: @"?", @"reason": reason ?: @"?" }];
}

#pragma mark - 诊断

- (void)appendStatusTo:(NSMutableString *)text {
    [self load];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (DKCatalogEntry *entry in _entries) {
        NSString *group = _groups[entry.group].title;
        [text appendFormat:@"  [%@] %@ %@ 档位=%ld%@\n", group.length ? group : @"未分组", entry.identifier,
            [self titleForEntry:entry] ?: @"（无名称）", (long)[defaults integerForKey:[self modeKeyForEntry:entry]],
            [self customNameForIdentifier:entry.identifier] ? @" 已改名" : @""];
    }
    for (NSDictionary *rejected in _rejected) {
        [text appendFormat:@"  未入列 %@：%@\n", rejected[@"id"], rejected[@"reason"]];
    }
}

@end
