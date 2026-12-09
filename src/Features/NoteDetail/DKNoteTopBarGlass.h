// DKNoteTopBarGlass.h — 图文详情页顶栏玻璃引擎：按语义部件排布玻璃与元素，态切换时配对形变，管理栏透明与内容溢出。
#pragma once

#import <UIKit/UIKit.h>

#import "DKNoteTopBarModel.h"

/// 各布局样式登记到 DKLayoutVariant 时共用的功能名。
static NSString *const kDKNoteTopBarFeature = @"图文详情页顶栏";

/// 一块已放置的玻璃。
@interface DKNoteTopBarSlot : NSObject
@property (nonatomic, weak, readonly) UIView *view;
/// 玻璃位置，顶栏坐标。
@property (nonatomic, readonly) CGRect frame;
/// 部件平移前的中心，顶栏坐标；宿主按原生布局判定点击时以它为目标点。
@property (nonatomic, readonly) CGPoint layoutCenter;
@end

#ifdef __cplusplus
extern "C" {
#endif

/// 按部件同步顶栏玻璃与元素位置，返回本轮可点的玻璃（返回、搜索，以及作者态的头像、昵称、关注）。
/// animate 为 YES 时须在调用方的 UIView 动画内调用，中部玻璃随态切换配对形变。
API_AVAILABLE(ios(26.0))
NSArray<DKNoteTopBarSlot *> *DKNoteTopBarApply(UIView *bar, DKNoteTopBarParts *parts, BOOL animate);

/// 还原引擎对该顶栏做过的全部改动；未接管过时什么也不做。
void DKNoteTopBarRestore(UIView *bar);

/// 引擎正在同步该顶栏；本模块写视图引发的宿主回调据此跳过。
BOOL DKNoteTopBarSyncing(UIView *bar);

/// 登记顶栏的重新同步入口，同一顶栏只登记一次；设置变化时 DKNoteRefreshTopBars 逐个调用。
void DKNoteTopBarTrack(UIView *bar, void (^resync)(UIView *bar));

/// 该视图是否为已登记的顶栏。
BOOL DKNoteTopBarTracked(UIView *view);

/// 主线程调用：让该顶栏按当前设置与页面状态重新同步；未登记时什么也不做。
void DKNoteTopBarResync(UIView *bar);

/// 主线程调用：让所有存活顶栏按当前设置重新同步。
void DKNoteRefreshTopBars(void);

#ifdef __cplusplus
}
#endif
