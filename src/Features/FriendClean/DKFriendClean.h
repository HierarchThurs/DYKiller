// DKFriendClean.h — 朋友页精简：顶栏、私信图标与朋友推荐卡片过滤（作品行与昵称右侧标签复用播放页精简）。

#ifndef DKFriendClean_h
#define DKFriendClean_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 设置改变后立即刷新（主线程执行）。
void DKFriendCleanRefresh(void);

/// 输出各项档位与已见视图的状态，供调试探针使用。
NSString *DKFriendCleanStatus(void);

/// 顶栏部分的刷新与诊断；由 DKFriendCleanRefresh 与诊断探针调用。
void DKFriendCleanTopBarRefresh(void);
NSString *DKFriendCleanTopBarStatus(void);

/// 私信图标部分的刷新与诊断；由 DKFriendCleanRefresh 与诊断探针调用。
void DKFriendCleanSendMessageRefresh(void);
NSString *DKFriendCleanSendMessageStatus(void);

/// 朋友推荐卡片的过滤开关与计数，供诊断探针输出。
NSString *DKFriendRecommendCardStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKFriendClean_h */
