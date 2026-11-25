// DKBackupCodec.h — 备份文件的 JSON 编解码与文件读写（图片附字节数与 sha256）。

#ifndef DKBackupCodec_h
#define DKBackupCodec_h

#import "DKBackupModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DKBackupErrorCode) {
    DKBackupErrorUnreadable = 1,
    DKBackupErrorTooLarge,
    DKBackupErrorNotBackup,
    DKBackupErrorCorrupted,
    DKBackupErrorNewerVersion,
    DKBackupErrorWriteFailed,
};

#ifdef __cplusplus
extern "C" {
#endif

/// 错误的 localizedDescription 即给用户看的原因。
extern NSString *const DKBackupErrorDomain;
extern const unsigned long long DKBackupMaxFileBytes;

NSError *DKBackupMakeError(DKBackupErrorCode code, NSString *_Nullable detail);

/// 导出文件名：DYKiller_Backup_yyyyMMdd_HHmmss.dykbackup。
NSString *DKBackupFileName(NSDate *date);

/// 把各项的当前存值编码成备份。source 为 plugin / app / system；glassAvailable 为 NO 时不写受玻璃守卫的项。
NSData *_Nullable DKBackupEncode(NSArray<DKBackupEntry *> *entries, id<DKSettingsStore> store,
                                 NSDictionary<NSString *, NSString *> *source, NSDate *date,
                                 BOOL glassAvailable, NSError **error);

/// 解析备份：校验格式、版本与各节结构，核对图片的字节数与 sha256；值的规范化在算计划时进行。
DKBackupDocument *_Nullable DKBackupDecode(NSData *data, NSError **error);

NSData *_Nullable DKBackupReadFile(NSString *path, NSError **error);

/// 恢复默认用的文档：各项的值全部为「未设置」。
DKBackupDocument *DKBackupDefaultsDocument(NSArray<DKBackupEntry *> *entries);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif /* DKBackupCodec_h */
