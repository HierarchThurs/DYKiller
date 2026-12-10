// DKSearchOverlay.h — 设置页搜索覆盖层：玻璃圆钮、搜索胶囊与结果面板。

#ifndef DKSearchOverlay_h
#define DKSearchOverlay_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 给 DYKiller 设置页挂上搜索入口；非本插件的页忽略。
void DKSearchAttach(UIViewController *page);

/// 撤销搜索入口，并撤掉为圆钮预留的底部占位。
void DKSearchDetach(UIViewController *page);

/// 按页面尺寸重算底部预留高度（让最后一行能滚到圆钮之上）。
void DKSearchUpdateInsets(UIViewController *page);

/// 若搜索层正处于展开态则立即收起，保持入口与底部占位不变。
void DKSearchCollapseIfNeeded(UIViewController *page);

#ifdef __cplusplus
}
#endif

#endif /* DKSearchOverlay_h */
