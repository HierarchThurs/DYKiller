// DKChatFloatingGlass.h — 聊天页浮动层的玻璃：表情提示芯片、最近照片条与列表底部提示。

#ifndef DKChatFloatingGlass_h
#define DKChatFloatingGlass_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 设置变化或输入页出现时，把见过的芯片、照片条与底部提示按当前设置重新同步（不生效时还原）。
void DKChatFloatingGlassRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKChatFloatingGlass_h */
