// DKCatalog.h — 动态类型目录：本机收录运行时遇到的类型，提供稳定身份、首次原文、旧设置键、逐项档位键与自定义名称。

#ifndef DKCatalog_h
#define DKCatalog_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 目录分组：设置页按分组顺序列出已收录类型；标题为空表示目录只有一区。
@interface DKCatalogGroup : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *icon;
+ (instancetype)groupWithTitle:(NSString *)title icon:(NSString *)icon;
- (instancetype)init NS_UNAVAILABLE;
@end

/// 已收录项：身份、首次原文（可无）、旧设置键（可无）与分组序号。
@interface DKCatalogEntry : NSObject
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly, nullable) NSString *raw;
@property (nonatomic, copy, readonly, nullable) NSString *legacy;
@property (nonatomic, readonly) NSUInteger group;
- (instancetype)init NS_UNAVAILABLE;
@end

typedef NS_ENUM(NSInteger, DKCatalogRecordResult) {
    DKCatalogRecordSettled,    // 已在目录中、并入同一旧设置键的项、因无名称不入列，或本次已登记
    DKCatalogRecordDeferred,   // 登记条件暂不满足或目录已满，之后再试
};

/// 目录只在主线程读写；落盘格式为字典数组 { id, raw, legacy, group }。
@interface DKCatalog : NSObject

@property (nonatomic, copy, readonly) NSString *modePrefix;
@property (nonatomic, copy, readonly) NSString *namePrefix;
/// 旧设置键，按界面顺序；这些类型的档位沿用旧键。
@property (nonatomic, copy, readonly) NSArray<NSString *> *legacyKeys;
@property (nonatomic, copy, readonly) NSArray<DKCatalogGroup *> *groups;

/// storageKey 为本机目录落盘键（不进备份）；legacyTitles 为有序的 @[ 旧设置键, 语义名 ]；
/// genericTitles 为只表示类型泛称的标题，登记时补上描述。
- (instancetype)initWithStorageKey:(NSString *)storageKey
                        modePrefix:(NSString *)modePrefix
                        namePrefix:(NSString *)namePrefix
                      legacyTitles:(NSArray<NSArray<NSString *> *> *)legacyTitles
                            groups:(NSArray<DKCatalogGroup *> *)groups
                     genericTitles:(nullable NSSet<NSString *> *)genericTitles NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (NSArray<DKCatalogEntry *> *)entries;
- (NSArray<DKCatalogEntry *> *)entriesInGroup:(NSUInteger)group;
- (nullable NSString *)legacyTitleForKey:(nullable NSString *)key;

/// 身份编码后不超过上限、可作为键后缀。
- (BOOL)isValidIdentifier:(nullable NSString *)identifier;
/// 身份已收录，或已并入某个已收录项。
- (BOOL)containsIdentifier:(nullable NSString *)identifier;

/// 逐项档位键：legacy 非空时为 legacy，否则为「前缀 + 编码后的身份」。不读目录，任意线程可调用。
- (nullable NSString *)modeKeyForIdentifier:(nullable NSString *)identifier legacy:(nullable NSString *)legacy;
- (NSString *)modeKeyForEntry:(DKCatalogEntry *)entry;
/// 键属于本目录的逐项档位（前缀族或旧设置键）。
- (BOOL)ownsModeKey:(nullable NSString *)key;
/// 存在非「显示」的逐项档位，含未在本机收录、由备份恢复的身份。会枚举 NSUserDefaults，调用方自行缓存。
- (BOOL)hasAdjustedMode;

- (nullable NSString *)nameKeyForIdentifier:(NSString *)identifier;
- (nullable NSString *)customNameForIdentifier:(NSString *)identifier;
/// 界面标题：用户改名 > 旧设置语义名 > 首次原文。
- (nullable NSString *)titleForEntry:(DKCatalogEntry *)entry;
/// 身份的界面标题：已收录或已并入时按所属项，否则为 legacy 的语义名。
- (nullable NSString *)titleForIdentifier:(NSString *)identifier legacy:(nullable NSString *)legacy;

/// 首次原文：标题为空、只是泛称或与已收录项重名时补上描述，并截断到设置行可容纳的长度。
- (nullable NSString *)rawTitleWithTitle:(nullable NSString *)title
                                  detail:(nullable NSString *)detail
                              identifier:(NSString *)identifier;

/// 登记一个类型。目录中已有、可并入同一旧设置键的已收录项或没有可用名称时不调用 admit；
/// 新类型在 admit 返回 YES 后写入目录并落盘。admit 为空视为满足。
- (DKCatalogRecordResult)recordIdentifier:(NSString *)identifier
                                      raw:(nullable NSString *)raw
                                   legacy:(nullable NSString *)legacy
                                    group:(NSUInteger)group
                                    admit:(nullable BOOL (^)(void))admit;

/// 记录未入列原因（只保留最近若干条），供诊断输出。
- (void)rejectIdentifier:(NSString *)identifier reason:(NSString *)reason;

/// 诊断：逐行输出已收录项（分组、身份、标题、档位、是否改名）与未入列原因。
- (void)appendStatusTo:(NSMutableString *)text;

@end

NS_ASSUME_NONNULL_END

#endif /* DKCatalog_h */
