// DKChatInputList.h — 悬浮玻璃下的消息列表延伸：上沿到物理顶部、非键盘态到底部，inset 同步补偿。

#ifndef DKChatInputList_h
#define DKChatInputList_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 设置变化或输入页出现时，按当前状态撤掉或重新延伸已登记的消息列表。
void DKChatInputListRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKChatInputList_h */
