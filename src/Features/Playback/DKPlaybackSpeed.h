// DKPlaybackSpeed.h — 倍速：当前播放器、按长按面板语义选倍速、强制模式保持的倍速与悬浮按钮档位表。

#ifndef DKPlaybackSpeed_h
#define DKPlaybackSpeed_h

#import "DouyinHeaders.h"

#ifdef __cplusplus
extern "C" {
#endif

/// 最近开始播放且当前可显示悬浮按钮的倍速控制器；页面消失、清屏或被面板遮挡时为 nil。
AWEDPlayerSpeedController *DKSpeedCurrentController(void);

/// 抖音是否给该作品倍速调节（长按面板是否出倍速行）。
BOOL DKSpeedControllerAdjustable(AWEDPlayerSpeedController *controller);

/// 下发悬浮按钮选定的倍速；悬浮按钮开启「倍速持续生效」时记为后续视频保持的倍速，选 1 一律清除保持。
void DKSpeedSelect(AWEDPlayerSpeedController *controller, double speed);

/// 原生与悬浮按钮两侧的持续生效均关闭时清除保持的倍速。
void DKSpeedClearStickyIfUnused(void);

/// 悬浮按钮档位：按用户排序，必含 1。
NSArray<NSNumber *> *DKSpeedFloatSpeeds(void);

/// 档位表的默认值与上限。
extern NSString *const DKSpeedFloatDefaultList;
extern const NSUInteger DKSpeedFloatMaximumCount;

/// 把用户输入或存值解析成档位：大于 0 的十进制数，保留到 6 位小数；不合法返回 nil 并给出原因。
NSNumber *DKSpeedParse(NSString *text, NSString **reason);

/// 两个倍速是否视为同一档（容得下播放器 float 倍率的精度损失）。
BOOL DKSpeedEqual(double a, double b);

/// 档位存值的规范写法（如 1、1.25、0.125），不用科学计数法。
NSString *DKSpeedStoredText(double speed);

/// 档位的显示文字，与抖音一致：1.0x、1.25x、2.0x。
NSString *DKSpeedDisplayText(double speed);

/// 调试导出：当前控制器与悬浮按钮的认定状态。
NSString *DKPlaybackSpeedStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKPlaybackSpeed_h */
