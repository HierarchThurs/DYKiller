// DKCompatGlassView.m — UIKit-only glass approximation for systems without UIGlassEffect.
#import "DKCompatGlassView.h"
#import <QuartzCore/QuartzCore.h>

@implementation DKCompatGlassView {
    UIVisualEffectView *_blurView;
    UIView *_tintView;
    CAGradientLayer *_highlightLayer;
    CALayer *_edgeLayer;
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

    UIBlurEffectStyle style = clear ? UIBlurEffectStyleSystemUltraThinMaterial
                                    : UIBlurEffectStyleSystemThinMaterial;
    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
    _blurView.userInteractionEnabled = NO;
    _blurView.frame = self.bounds;
    _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _blurView.layer.masksToBounds = YES;
    _blurView.layer.cornerCurve = kCACornerCurveContinuous;
    _blurView.layer.cornerRadius = self.layer.cornerRadius;
    [self addSubview:_blurView];

    _tintView = [[UIView alloc] initWithFrame:self.bounds];
    _tintView.userInteractionEnabled = NO;
    _tintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:clear ? 0.055 : 0.095];
    [self addSubview:_tintView];

    _highlightLayer = [CAGradientLayer layer];
    _highlightLayer.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.0].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:clear ? 0.22 : 0.30].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.0].CGColor];
    _highlightLayer.locations = @[@0.0, @0.12, @0.42];
    _highlightLayer.startPoint = CGPointMake(0.0, 0.0);
    _highlightLayer.endPoint = CGPointMake(1.0, 1.0);
    [self.layer addSublayer:_highlightLayer];

    _edgeLayer = [CALayer layer];
    _edgeLayer.backgroundColor = [UIColor colorWithWhite:1 alpha:clear ? 0.25 : 0.32].CGColor;
    [self.layer addSublayer:_edgeLayer];
    return self;
}

- (void)setClear:(BOOL)clear {
    if (_clear == clear) return;
    _clear = clear;
    UIBlurEffectStyle style = clear ? UIBlurEffectStyleSystemUltraThinMaterial
                                    : UIBlurEffectStyleSystemThinMaterial;
    _blurView.effect = [UIBlurEffect effectWithStyle:style];
    _tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:clear ? 0.055 : 0.095];
    _highlightLayer.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.0].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:clear ? 0.22 : 0.30].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.0].CGColor];
    _edgeLayer.backgroundColor = [UIColor colorWithWhite:1 alpha:clear ? 0.25 : 0.32].CGColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _blurView.frame = self.bounds;
    _blurView.layer.cornerRadius = self.layer.cornerRadius;
    _highlightLayer.frame = self.bounds;
    _edgeLayer.frame = CGRectMake(0, 0, CGRectGetWidth(self.bounds), 1.0);
}
@end
