// DKNoteDetailGlassShared.h — 图文详情页顶栏/底栏玻璃共用的尺寸常量、命中登记与内容溢出接口。
#pragma once

#import <UIKit/UIKit.h>

@interface DKNoteGlassHit : NSObject
+ (instancetype)hitWithRect:(CGRect)rect target:(UIView *)target;
@end

#ifdef __cplusplus
extern "C" {
#endif

extern const CGFloat kDKNoteTopHeight;
extern const CGFloat kDKNoteEdge;
extern const CGFloat kDKNoteClusterGap;
// 小于返回、头像与昵称之间的 4pt 间距，静止时玻璃保持独立。
extern const CGFloat kDKNoteGlassMergeSpacing;
extern const CGFloat kDKNoteNamePadding;

BOOL DKNoteGlassEnabled(void);
void DKNoteSetGlassHits(UIView *bar, NSArray<DKNoteGlassHit *> *hits);
UIView *DKNoteGlassTargetAtPoint(UIView *bar, CGPoint point);
UIScrollView *DKNoteScrollerForBar(UIView *bar);
void DKNoteSetContentOverflow(UIView *bar, BOOL overflow);
void DKNoteRefreshNativeTopBars(void);
void DKNoteSetSegmentedOverflow(UIView *bar, BOOL enabled);
void DKNoteInstallSegmentedOverflowHooks(void);
// 原生顶栏最近一次同步读到的标题态标签；未同步过返回 nil。
UILabel *DKNoteNativeTitleLabel(UIView *bar);
BOOL DKNoteSingleTabCollapsed(UIView *bar);
void DKNoteResetSingleTab(UIView *bar);
void DKNoteInstallSingleTabHooks(Class barClass);

#ifdef __cplusplus
}
#endif
