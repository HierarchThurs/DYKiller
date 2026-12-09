// DKComposeTouchRemap.h — KMP Compose 渲染布局观察与触摸坐标换算接口。

#pragma once

#import <UIKit/UIKit.h>

@interface DKComposeTouchRegion : NSObject
/// 把 sourceView 坐标下的区域与原生目标点换算到 touchView 坐标系。
+ (instancetype)regionWithRect:(CGRect)rect target:(CGPoint)target
                    sourceView:(UIView *)sourceView touchView:(UIView *)touchView;
@end

#ifdef __cplusplus
extern "C" {
#endif

/// 注册渲染布局后的主线程回调（模块级，各回调自行识别目标宿主）。
void DKComposeObserveRenderLayout(void (^observer)(UIView *renderView));

/// 为指定行登记布局后的主线程回调，传 nil 注销。回调应弱引用其宿主。
void DKComposeSetRowLayoutObserver(UIView *row, void (^observer)(UIView *row));

/// 为渲染视图登记子视图增删后的主线程回调，传 nil 注销。子视图增删不触发渲染视图布局；
/// 同一轮的多次增删合并为一次，在增删完成后的下一次主队列回调里调用。只响应位于窗口中的渲染视图，
/// 重新进入窗口时由布局回调补同步。回调应弱引用其宿主。
void DKComposeSetContentObserver(UIView *renderView, void (^observer)(UIView *renderView));

/// 沿渲染视图的父链查找 Compose 的触摸视图。
UIView *DKComposeTouchView(UIView *renderView);

/// 替换该触摸视图的换算表，区域重叠时取最先登记的一项；传 nil 清除。局部坐标命中换算由 DKComposeHooks 的 UITouch 钩子读取。
void DKComposeSetTouchRegions(UIView *touchView, NSArray<DKComposeTouchRegion *> *regions);

#ifdef __cplusplus
}
#endif
