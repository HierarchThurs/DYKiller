// DKAudioSignal.h — 线性 PCM 下混与离线信号分析（实时入口零分配）。

#ifndef DKAudioSignal_h
#define DKAudioSignal_h

#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 把线性 PCM 下混为单声道 Float32，返回实际写入帧数；读不出的帧计入 unreadableFrames。
uint32_t DKAudioSignalDownmix(const AudioBufferList *bufferList,
                              const AudioStreamBasicDescription *format,
                              uint32_t frameCount,
                              float *output,
                              uint32_t outputCapacity,
                              uint64_t *unreadableFrames);

/// 单声道 Float32 样本封装为 32 位浮点 WAV（单声道、44 字节头）。
NSData *DKAudioSignalFloatWAV(const float *samples, uint64_t frameCount, double sampleRate);

/// RMS / 峰值 / 直流分量 / 过零率。
NSDictionary *DKAudioSignalMetrics(const float *samples, uint64_t count);

/// 40 Hz–奈奎斯特的 32 段幅度谱，供离线频谱分析。
NSArray<NSNumber *> *DKAudioSignalFrequencyBands(const float *samples,
                                                 uint64_t available,
                                                 double sampleRate);

/// 下混布局、静音、频谱、WAV 与容量边界自检。
NSDictionary *DKAudioSignalSyntheticValidation(void);

/// 共用的 1024 点 DFT setup（进程内只建一次），供 DKAudioLevels 逐帧复用以免反复创建。失败返回 NULL。
void *DKAudioSignalDFTSetup1024(void);

#ifdef __cplusplus
}
#endif

#endif /* DKAudioSignal_h */
