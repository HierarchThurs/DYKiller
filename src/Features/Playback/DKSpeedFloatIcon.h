// DKSpeedFloatIcon.h — 倍速悬浮按钮的自定义图标：导入（静态图或 GIF）、存储与读取。

#ifndef DKSpeedFloatIcon_h
#define DKSpeedFloatIcon_h

#import <UIKit/UIKit.h>
#import "DKSettingsValue.h"

#ifdef __cplusplus
extern "C" {
#endif

/// 自定义图标；GIF 为动图。未设置返回 nil。
UIImage *DKSpeedFloatIconImage(void);

/// 图标文件被恢复或删除后丢掉缓存。
void DKSpeedFloatIconReload(void);

/// 图标文件的落盘值声明（备份用）。
DKSettingsValue *DKSpeedFloatIconValue(void);

/// 弹出图标设置：预览、从相册 / 文件选择、恢复默认；成功更换或恢复后调用 didChange。
void DKSpeedFloatIconShowPicker(UIViewController *presenter, dispatch_block_t didChange);

#ifdef __cplusplus
}
#endif

#endif /* DKSpeedFloatIcon_h */
