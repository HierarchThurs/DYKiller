// DKChatEmojiTabGlass.h — 表情面板顶部页签与搜索入口的浮动玻璃。

#ifndef DKChatEmojiTabGlass_h
#define DKChatEmojiTabGlass_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 设置或外观变化时，把见过的页签与搜索入口按当前设置重新同步（不生效时还原）。
void DKChatEmojiTabGlassRefresh(void);

#ifdef __cplusplus
}
#endif

#endif /* DKChatEmojiTabGlass_h */
