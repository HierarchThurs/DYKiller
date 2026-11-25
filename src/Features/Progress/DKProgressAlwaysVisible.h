// DKProgressAlwaysVisible.h — 进度条常显功能的探针输出接口。

#ifndef DKProgressAlwaysVisible_h
#define DKProgressAlwaysVisible_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 开关与已见进度条状态机的判定、外观，一段多行文字，供探针输出。
NSString *DKProgressAlwaysVisibleStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKProgressAlwaysVisible_h */
