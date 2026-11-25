// DKGlassTabBar.h — 悬浮玻璃底栏的公开实例查询、刷新、动态收缩入口与诊断状态。

#ifndef DKGlassTabBar_h
#define DKGlassTabBar_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 悬浮玻璃底栏是否开启（系统支持且开关打开）。开启时抖音自绘底栏的背景与按钮由玻璃底栏接管。
BOOL DKGlassTabBarActive(void);

/// 当前挂载中的玻璃底栏；功能关闭时为 nil。
UITabBar *DKGlassTabBarCurrent(void);

/// 当前挂在抖音底栏下的玻璃底栏视图：动态收缩开启时是私有控制器的 view，否则是 UITabBar 本身。
UIView *DKGlassBarHostCurrent(void);

/// 动态收缩：切换收缩状态。形变由系统完成；系统入口不可用时保持展开。
void DKGlassTabBarSetCollapsed(BOOL collapsed);
/// 底板被系统显示时调用：收缩状态下胶囊显示，说明点圆键开始展开，同步内部状态。
void DKGlassTabBarPlatterDidShow(UIView *platter);
/// 收缩底板；未建立时为 nil。
UIView *DKGlassTabBarCollapsePlatter(void);
/// 收缩底板在 UITabBar 内的位置与尺寸。UIKit 写入时一律换成这个值。
CGRect DKGlassTabBarCollapseFrame(void);
/// 收缩状态下接收触摸的圆键；未收缩时为 nil。
UIView *DKGlassTabBarCollapsedHitView(void);

/// 按当前设置重跑一次挂载与几何。给设置页用：改完立刻生效，不必等抖音下一次布局。
void DKGlassTabBarRefresh(void);

/// 拍摄图标当前用的四周内缩：抖音原图与自定义圆形图标是两档。探针据此报告几何。
CGFloat DKGlassPlusIconInset(void);

/// 当前挂载中的拍摄圆键；功能关闭时为 nil。
UIVisualEffectView *DKGlassPlusKeyCurrent(void);

/// 底栏玻璃的材质：模糊 / 清透档与深色染色跟胶囊、拍摄圆键一致。供底栏上的其他玻璃共用。
UIGlassEffect *DKGlassTabBarMakeEffect(UIUserInterfaceStyle style, BOOL interactive) API_AVAILABLE(ios(26.0));

/// 悬浮胶囊底板（iOS 26 的 _UITabBarPlatterView，iOS 27 的 _UITabBarItemPlatterView）。音频可视化的环绕轮廓以它为准。
UIView *DKGlassPlatterCurrent(void);

/// 悬浮胶囊底板（platter.glassEffect）材质状态。
NSString *DKGlassPlatterGlassStatus(void);

/// 胶囊几何状态（项目数、目标与实测宽度、内缩与尺寸缩放）。
NSString *DKGlassGeometryStatus(void);

/// 内容取色状态（极性、选中/未选中颜色与判据来源）。
NSString *DKGlassInkStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKGlassTabBar_h */
