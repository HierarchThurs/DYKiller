// DKProgressOffset.h — 进度条与图片指示器上移的布局入口与探针接口。

#ifndef DKProgressOffset_h
#define DKProgressOffset_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 进度条容器布局后登记并测量进度条原生底边位置。
void DKProgressOffsetLayoutContainer(UIView *container);

/// 图片指示器布局或入窗后同步上移并测量原生底边（仅处理播放交互层实例）。
void DKStoryIndicatorLayout(UIView *view);

/// 底部栏目以进度条原位为对齐零点；两条参考线重合时优先提示进度条。
NSString *DKRelatedBarOffsetNote(NSInteger value);

/// 设置、本机测量基准与进度条/图片指示器当前状态，供探针输出。
NSString *DKProgressOffsetStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKProgressOffset_h */
