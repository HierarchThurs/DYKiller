// DKTabBarProbe.h — 底栏探针：只读采集底栏与首页 feed 的运行时状态。

#ifndef DKTabBarProbe_h
#define DKTabBarProbe_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 生成底栏探针报告文本（只读采集，不改变任何状态）。
NSString *DKTabBarProbeReport(void);

#ifdef __cplusplus
}
#endif

#endif /* DKTabBarProbe_h */
