// DKDebugInspector.h — 全局扳手浮层的安装与刷新入口。

#ifndef DKDebugInspector_h
#define DKDebugInspector_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

void DKDebugInspectorInstall(void);
void DKDebugInspectorRefreshOverlay(void);

#ifdef __cplusplus
}
#endif

#endif /* DKDebugInspector_h */
