// DKChatInputPendant.h — 聊天页小火人挂件吸附输入区时的水平居中。

#ifndef DKChatInputPendant_h
#define DKChatInputPendant_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 设置变化时按当前设置重新定位见过的挂件（不生效时回到原生横向位置）。
void DKChatInputPendantRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKChatInputPendant_h */
