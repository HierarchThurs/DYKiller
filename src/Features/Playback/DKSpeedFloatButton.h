// DKSpeedFloatButton.h — 倍速悬浮按钮：浮在播放页窗口顶层，可拖动贴边，点按切到下一档倍速。

#ifndef DKSpeedFloatButton_h
#define DKSpeedFloatButton_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 按开关、当前播放器、倍速与图标重算按钮的显隐、位置与读数；幂等，主线程调用。
void DKSpeedFloatSync(void);

/// 默认图标的按钮外观（设置页预览用）：显示 speed 读数。
UIView *DKSpeedFloatMakePreview(double speed);

#ifdef __cplusplus
}
#endif

#endif /* DKSpeedFloatButton_h */
