// DKCatalogSettings.h — 动态目录的设置界面：已收录类型的三档行、重命名入口、落盘值声明与描述。

#ifndef DKCatalogSettings_h
#define DKCatalogSettings_h

#import "DKSettings.h"
#import "DKCatalog.h"

#ifdef __cplusplus
extern "C" {
#endif

/// 三档选项：显示 / 隐藏 / 移除，下标即存值。
NSArray<NSString *> *DKCatalogModeOptions(void);

/// 分组的分区标题；分组标题为空时为「已收录类型」。
NSString *DKCatalogGroupTitle(DKCatalogGroup *group);

/// 某一分组已收录类型的三档行：标题取目录名称，图标取分组图标，ⓘ 为 info；onChange 可空。
NSArray<AWESettingItemModel *> *DKCatalogModeRows(DKCatalog *catalog, NSUInteger group, NSString *info,
                                                  dispatch_block_t onChange);

/// 重命名入口：点开后按目录、分组列出已收录类型的名称输入框；全部目录都没有已收录项时弹 emptyMessage。
AWESettingItemModel *DKCatalogRenameItem(NSString *key, NSArray<DKCatalog *> *catalogs, NSString *info,
                                         NSString *emptyMessage);

/// 目录的落盘值，依次为：逐项档位前缀族、自定义名称前缀族、各旧设置键的三档值。
NSArray<DKSettingsValue *> *DKCatalogValues(DKCatalog *catalog);

/// 由 DKCatalogValues 的规范值（自 values[offset] 起）生成描述片段：非「显示」的已收录项与旧设置项逐个列出
/// 「名称：档位」，本机未收录的身份合计为「未收录 N 项」，已改名的合计为「改名 N 项」。
/// adjusted 返回非「显示」的项数，可传 NULL。
NSArray<NSString *> *DKCatalogDescribeValues(NSArray *values, NSUInteger offset, DKCatalog *catalog,
                                             NSUInteger *adjusted);

#ifdef __cplusplus
}
#endif

#endif /* DKCatalogSettings_h */
