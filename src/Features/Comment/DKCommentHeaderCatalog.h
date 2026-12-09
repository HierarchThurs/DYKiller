// DKCommentHeaderCatalog.h — 评论区顶部业务标签与评论分页的动态目录：旧设置键、生效档位、收录与诊断。

#ifndef DKCommentHeaderCatalog_h
#define DKCommentHeaderCatalog_h

#import "DKCatalog.h"
#import "DKUtils.h"

typedef NS_ENUM(NSUInteger, DKCommentHeaderCatalogKind) {
    DKCommentHeaderCatalogTopTags,
    DKCommentHeaderCatalogTabs,
};

#ifdef __cplusplus
extern "C" {
#endif

DKCatalog *DKCommentHeaderCatalogOf(DKCommentHeaderCatalogKind kind);

/// 「移除全部」开关键。
NSString *DKCommentHeaderCatalogMasterKey(DKCommentHeaderCatalogKind kind);

/// 基础「评论」页的 tab 值：始终保留，也是评论分页数组的判据。
extern const NSUInteger DKCommentBaseTab;

/// 分页身份：tab 值的十进制文本；基础「评论」页与无效值返回 nil。
NSString *DKCommentTabIdentifier(NSUInteger tab);

/// 分页标题去掉末尾以空格分隔的计数，例如「评论 181」为「评论」。
NSString *DKCommentTabTitle(id title);

/// 生效档位：identifier 为空时为显示；「移除全部」开启时为移除；否则为逐项档位，已有单项键的类型沿用单项键。
/// 不读目录，任意线程可调用。
DKDisplayMode DKCommentHeaderItemMode(DKCommentHeaderCatalogKind kind, NSString *identifier);

/// 登记遇到的类型，仅在主线程生效：「移除全部」开启时暂停收录并返回 NO；已收录、身份无效或登记完成返回 YES。
/// raw 只在身份尚未收录时调用，返回首次原文。
BOOL DKCommentHeaderRecord(DKCommentHeaderCatalogKind kind, NSString *identifier, NSString *(^raw)(DKCatalog *catalog));

/// 顶部标签存在非显示的生效档位：「移除全部」开启，或任一逐项档位不是显示。逐项部分缓存到下一次设置改值。
BOOL DKCommentTopTagsActive(void);

/// 设置页改值与备份恢复后调用。
void DKCommentHeaderCatalogDidChange(void);

/// 身份的界面标题：已收录时按目录名称，未收录时为单项键的语义名；都没有时返回 nil。仅主线程。
NSString *DKCommentHeaderCatalogTitle(DKCommentHeaderCatalogKind kind, NSString *identifier);

/// 诊断：两个目录的「移除全部」状态、已收录项与未入列原因。
void DKCommentHeaderCatalogAppendStatus(NSMutableString *text);

#ifdef __cplusplus
}
#endif

#endif /* DKCommentHeaderCatalog_h */
