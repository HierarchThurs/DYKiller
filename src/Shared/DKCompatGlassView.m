// DKCompatGlassView.m — subtle native UIKit material for systems without UIGlassEffect.
#import "DKCompatGlassView.h"

@implementation DKCompatGlassView {
    UIVisualEffectView *_blurView;
    UIView *_tintView;
}

- (instancetype)initWithClear:(BOOL)clear {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.layer.masksToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = 18.0;
    _clear = clear;

    // Prefer Apple's native, restrained material blur over the previous
    // decorative gradient/highlight treatment.
    UIBlurEffectStyle style = clear ? UIBlurEffectStyleSystemUltraThinMaterial
                                    : UIBlurEffectStyleSystemThinMaterial;
    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
    _blurView.userInteractionEnabled = NO;
    _blurView.frame = self.bounds;
    _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _blurView.layer.masksToBounds = YES;
    _blurView.layer.cornerCurve = kCACornerCurveContinuous;
    _blurView.layer.cornerRadius = self.layer.cornerRadius;
    _blurView.alpha = clear ? 1.0 : 0.88;
    [self addSubview:_blurView];

    // A very light neutral wash keeps the material legible without making it milky.
    _tintView = [[UIView alloc] initWithFrame:self.bounds];
    _tintView.userInteractionEnabled = NO;
    _tintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tintView.backgroundColor = clear ? UIColor.clearColor : [UIColor colorWithWhite:1.0 alpha:0.025];
    [self addSubview:_tintView];
    return self;
}

- (void)setClear:(BOOL)clear {
    if (_clear == clear) return;
    _clear = clear;
    UIBlurEffectStyle style = clear ? UIBlurEffectStyleSystemUltraThinMaterial
                                    : UIBlurEffectStyleSystemThinMaterial;
    _blurView.effect = [UIBlurEffect effectWithStyle:style];
    // Reduce the visual density of the ultra-thin clear material so video detail
    // remains visible through the fallback renderer on iOS 18–25.
    _blurView.alpha = clear ? 1.0 : 0.88;
    _tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:clear ? 0.006 : 0.025];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _blurView.frame = self.bounds;
    _blurView.layer.cornerRadius = self.layer.cornerRadius;
}
@end
