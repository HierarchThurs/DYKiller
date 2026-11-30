// DKCompatGlassView.h — iOS 14–25 fallback renderer for DYKiller's glass surfaces.
#ifndef DKCompatGlassView_h
#define DKCompatGlassView_h
#import <UIKit/UIKit.h>

@interface DKCompatGlassView : UIView
@property (nonatomic, assign, getter=isClear) BOOL clear;
- (instancetype)initWithClear:(BOOL)clear;
@end

#endif
