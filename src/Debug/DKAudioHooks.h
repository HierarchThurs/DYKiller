// DKAudioHooks.h — 高层 hook 的覆盖自检：类/方法在不在、当前实现是不是我们的。

#ifndef DKAudioHooks_h
#define DKAudioHooks_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 每个被 hook 的类与方法：类在不在、方法在不在、当前实现是不是我们的。
/// 用 dladdr 反查 IMP 所属镜像判定，不依赖 Logos 内部结构。
/// 没有它，「命中 0 次」分不出是抖音没调还是 hook 没装上。
NSArray<NSDictionary *> *DKAudioHooksCoverageJSON(void);

#ifdef __cplusplus
}
#endif

#endif /* DKAudioHooks_h */
