// DKProfileSettingsEntry.h — 个人主页设置入口（功能区卡片与顶栏齿轮）的构造、刷新与命中接口。

#pragma once

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

BOOL DKProfileEntryInServiceArea(void);
BOOL DKProfileEntryInTopBar(void);
NSString *DKProfileEntryTitle(void);
UIImage *DKProfileEntryGearImage(CGSize size);
UIColor *DKProfileEntryInkColor(void);
void DKProfileEntryConfigureButton(UIButton *button);

void DKProfileComposeEntryRefresh(void);
void DKProfileTopEntryRefresh(void);
void DKProfileTopEntryLayout(UIView *container);
UIView *DKProfileTopEntryHit(UIView *container, CGPoint point, UIEvent *event);

#ifdef __cplusplus
}
#endif
