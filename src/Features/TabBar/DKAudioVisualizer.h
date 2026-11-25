// DKAudioVisualizer.h — 悬浮玻璃底栏的音频可视化（三位置 × 两形态）。

#ifndef DKAudioVisualizer_h
#define DKAudioVisualizer_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 由 DKGlassUpdate 末尾调用（确保几何已更新）；每次重读设置，位置或形态变化时自动重建。
void DKAudioVisualizerLayout(UIView *douyinBar);

#ifdef __cplusplus
}
#endif

#endif /* DKAudioVisualizer_h */
