// DKPlaybackCatalog.h — 播放页昵称上方标签与底部相关栏目的类型目录：行身份识别、区域统一档位与收录入口。
#ifndef DKPlaybackCatalog_h
#define DKPlaybackCatalog_h

#import <UIKit/UIKit.h>
#import "DKUtils.h"
#import "DKCatalog.h"

typedef NS_ENUM(NSUInteger, DKPlaybackCatalogKind) {
    DKPlaybackCatalogAnchors,
    DKPlaybackCatalogBottomBars,
};

/// 已收录项的分组：抖音标签（锚点族）、广告卡片（Lynx 推广卡片）。
typedef NS_ENUM(NSUInteger, DKPlaybackCatalogGroup) {
    DKPlaybackCatalogGroupLabel = 0,
    DKPlaybackCatalogGroupCard = 1,
};

#ifdef __cplusplus
extern "C" {
#endif

DKCatalog *DKPlaybackCatalogOf(DKPlaybackCatalogKind kind);

/// 区域统一档位键（0 显示 / 1 隐藏 / 2 移除）。
NSString *DKPlaybackCatalogMasterKey(DKPlaybackCatalogKind kind);

/// 元素栈是否为所属播放交互控制器的底部容器（底部相关栏目所在的栈）。
BOOL DKPlaybackCatalogStackIsBottom(UIView *stack);

/// 对应区域统一档位优先；不属于动态目录的区域返回 NO。
BOOL DKPlaybackCatalogRowMode(UIView *row, DKDisplayMode *mode);

/// 仅在所属作品正在展示、原生行可见、且统一档位为显示时登记；标题为空的身份不登记。
void DKPlaybackCatalogRecordRow(UIView *row);
void DKPlaybackCatalogRecordController(UIViewController *controller);

NSString *DKPlaybackCatalogStatus(void);

#ifdef __cplusplus
}
#endif
#endif
