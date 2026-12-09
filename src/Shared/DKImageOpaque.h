// DKImageOpaque.h — 图片与视图的非透明区域：按 alpha 求包围盒，结果按图片或视图缓存。
#ifndef DKImageOpaque_h
#define DKImageOpaque_h

#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif

/// 非透明像素的包围盒，单位为像素（CGImage 坐标，原点在左上）；没有位图或整张透明时为 CGRectNull。
CGRect DKImageOpaquePixelRect(UIImage *image);

/// 图片视图实际画出内容的区域（视图坐标）：没有图片或视图尺寸为 0 时为 CGRectNull，
/// 整张透明或没有位图时为整个视图。
CGRect DKImageOpaqueVisibleRect(UIImageView *icon);

/// 任意视图实际画出内容的区域（视图坐标）：图片视图按图片，其余按图层快照，快照结果按视图与尺寸缓存。
/// 视图尺寸为 0 时为 CGRectNull；快照整张透明（尚未绘制）时为整个视图且不缓存。主线程调用。
CGRect DKViewOpaqueVisibleRect(UIView *view);
#ifdef __cplusplus
}
#endif
#endif
