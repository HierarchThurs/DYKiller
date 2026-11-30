// DKGlassGuard.h — 液态玻璃与音频可视化的 iOS 26+ 系统守卫（低系统只灰显设置项，不装 hook）。

#ifndef DKGlassGuard_h
#define DKGlassGuard_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 当前系统是否具备液态玻璃 API（iOS 26.0+）。进程内只算一次。
BOOL DKGlassOSAvailable(void);

/// 该键是否属于液态玻璃 / 音频可视化守卫表。
BOOL DKGlassIsGatedKey(NSString *key);

/// Whether a gated preference has an iOS 14+ compatibility renderer in this build.
BOOL DKGlassHasCompatRenderer(NSString *key);

#ifdef __cplusplus
}
#endif

#endif /* DKGlassGuard_h */
