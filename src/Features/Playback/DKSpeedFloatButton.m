// DKSpeedFloatButton.m — 倍速悬浮按钮：默认仪表盘外观或自定义图标，拖动贴边记位置，点按按档位切倍速并提示。

#import "DKSpeedFloatButton.h"
#import "DKSpeedFloatIcon.h"
#import "DKPlaybackSpeed.h"
#import "DKAdjustRange.h"
#import "DKPrompt.h"
#import "DKKeys.h"
#import "DKUtils.h"
#include <math.h>

static const CGFloat kDKFloatBaseSide = 48.0;
static const CGFloat kDKFloatMinSide = 16.0;
static const CGFloat kDKFloatMargin = 10.0;
static const double kDKFloatDefaultY = 0.3;
static NSString *const kDKFloatPromptOwner = @"DYKiller.SpeedFloat";

static CGFloat DKFloatSide(void) {
    CGFloat scale = (CGFloat)DKAdjustValue(DKKeySpeedFloatScale) / 100.0;
    return MAX(kDKFloatMinSide, round(kDKFloatBaseSide * scale));
}

static CGFloat DKFloatAlpha(void) {
    return (CGFloat)DKAdjustValue(DKKeySpeedFloatAlpha) / 100.0;
}

// 按用户配置的倍速档位升序等分刻度弧：最小档起底 1/N，最大档与单档满弧，列表外倍速按相邻两档插值。
static CGFloat DKFloatArcFraction(double speed) {
    NSArray<NSNumber *> *sorted = [DKSpeedFloatSpeeds() sortedArrayUsingSelector:@selector(compare:)];
    NSUInteger count = sorted.count;
    if (count <= 1) return 1.0;
    double first = sorted.firstObject.doubleValue;
    double last = sorted.lastObject.doubleValue;
    if (speed <= first + 0.0001) return (CGFloat)(1.0 / (double)count);
    if (speed >= last - 0.0001) return 1.0;
    for (NSUInteger i = 0; i + 1 < count; i++) {
        double lo = sorted[i].doubleValue;
        double hi = sorted[i + 1].doubleValue;
        if (speed <= hi + 0.0001) {
            double t = hi > lo ? MIN(MAX((speed - lo) / (hi - lo), 0.0), 1.0) : 0.0;
            return (CGFloat)(((double)(i + 1) + t) / (double)count);
        }
    }
    return 1.0;
}

@interface DKSpeedFloatView : UIView
@property (nonatomic, strong) UIView *face;
@property (nonatomic, strong) UIVisualEffectView *material;
@property (nonatomic, strong) CAShapeLayer *track;
@property (nonatomic, strong) CAShapeLayer *progress;
@property (nonatomic, strong) UILabel *readout;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic) CGFloat laidOutSide;
@property (nonatomic) CGFloat visualAlpha;
- (void)showSpeed:(double)speed;
- (void)showIcon:(UIImage *)icon;
- (void)showAlpha:(CGFloat)alpha;
@end

@implementation DKSpeedFloatView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _visualAlpha = 1.0;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.28;
    self.layer.shadowRadius = 6.0;
    self.layer.shadowOffset = CGSizeMake(0.0, 2.0);

    _face = [[UIView alloc] initWithFrame:self.bounds];
    _face.layer.borderWidth = 0.5;
    _face.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    _face.clipsToBounds = YES;
    [self addSubview:_face];

    _material = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    [_face addSubview:_material];

    _track = [CAShapeLayer layer];
    _track.fillColor = UIColor.clearColor.CGColor;
    _track.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    _track.lineCap = kCALineCapRound;
    [_face.layer addSublayer:_track];

    _progress = [CAShapeLayer layer];
    _progress.fillColor = UIColor.clearColor.CGColor;
    _progress.strokeColor = UIColor.whiteColor.CGColor;
    _progress.lineCap = kCALineCapRound;
    _progress.strokeEnd = DKFloatArcFraction(1.0);
    [_face.layer addSublayer:_progress];

    _readout = [[UILabel alloc] init];
    _readout.textColor = UIColor.whiteColor;
    _readout.textAlignment = NSTextAlignmentCenter;
    _readout.adjustsFontSizeToFitWidth = YES;
    _readout.minimumScaleFactor = 0.5;
    [_face addSubview:_readout];

    _iconView = [[UIImageView alloc] initWithFrame:self.bounds];
    _iconView.contentMode = UIViewContentModeScaleAspectFit;
    _iconView.hidden = YES;
    [self addSubview:_iconView];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    if (side <= 0.0 || fabs(side - self.laidOutSide) < 0.01) return;
    self.laidOutSide = side;
    CGFloat ratio = side / kDKFloatBaseSide;

    self.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.bounds].CGPath;
    self.face.frame = self.bounds;
    self.face.layer.cornerRadius = side / 2.0;
    self.material.frame = self.face.bounds;

    CGPoint center = CGPointMake(side / 2.0, side / 2.0);
    CGFloat lineWidth = MAX(1.2, 2.6 * ratio);
    CGFloat radius = MAX(2.0, side / 2.0 - 5.5 * ratio);
    UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:center radius:radius
                                                   startAngle:M_PI * 0.75 endAngle:M_PI * 2.25 clockwise:YES];
    self.track.path = arc.CGPath;
    self.track.lineWidth = lineWidth;
    self.progress.path = arc.CGPath;
    self.progress.lineWidth = lineWidth;

    self.readout.frame = CGRectInset(self.face.bounds, MAX(2.0, 8.0 * ratio), 0.0);
    CGFloat fontSize = MAX(6.0, round(12.0 * ratio * 2.0) / 2.0);
    UIFontDescriptor *descriptor = [[UIFont systemFontOfSize:fontSize weight:UIFontWeightBold].fontDescriptor
        fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    self.readout.font = [UIFont fontWithDescriptor:descriptor size:fontSize];

    self.iconView.frame = self.bounds;
}

- (void)showSpeed:(double)speed {
    NSString *text = DKSpeedDisplayText(speed);
    if (![self.readout.text isEqualToString:text]) self.readout.text = text;
    CGFloat fraction = DKFloatArcFraction(speed);
    if (fabs(self.progress.strokeEnd - fraction) > 0.001) self.progress.strokeEnd = fraction;
    self.accessibilityValue = text;
}

- (void)showIcon:(UIImage *)icon {
    if (self.iconView.image != icon) self.iconView.image = icon;
    self.iconView.hidden = icon == nil;
    self.face.hidden = icon != nil;
    self.layer.shadowOpacity = icon ? 0.0f : (float)(0.28 * self.visualAlpha);
}

// 透明度只作用于内部视觉层，按钮本身保持 alpha=1，0% 时依然保留点击与拖动命中。
- (void)showAlpha:(CGFloat)alpha {
    self.visualAlpha = MIN(MAX(alpha, 0.0), 1.0);
    self.face.alpha = self.visualAlpha;
    self.iconView.alpha = self.visualAlpha;
    self.layer.shadowOpacity = self.iconView.hidden ? (float)(0.28 * self.visualAlpha) : 0.0f;
}

@end

UIView *DKSpeedFloatMakePreview(double speed) {
    DKSpeedFloatView *view = [[DKSpeedFloatView alloc] initWithFrame:CGRectMake(0.0, 0.0, kDKFloatBaseSide, kDKFloatBaseSide)];
    [view showSpeed:speed];
    view.userInteractionEnabled = NO;
    return view;
}

#pragma mark - 位置

// 存成「left:0.300」或「right:0.300」：贴哪条边，以及在安全区可用高度里的比例。
static CGRect DKFloatFrameInWindow(UIWindow *window) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:DKKeySpeedFloatPosition];
    NSArray<NSString *> *parts = [stored componentsSeparatedByString:@":"];
    BOOL left = parts.count == 2 && [parts[0] isEqualToString:@"left"];
    double fraction = parts.count == 2 ? MIN(MAX(parts[1].doubleValue, 0.0), 1.0) : kDKFloatDefaultY;
    CGFloat side = DKFloatSide();
    UIEdgeInsets insets = window.safeAreaInsets;
    CGSize size = window.bounds.size;
    CGFloat minY = insets.top + kDKFloatMargin;
    CGFloat maxY = MAX(minY, size.height - insets.bottom - kDKFloatMargin - side);
    CGFloat x = left ? insets.left + kDKFloatMargin : size.width - insets.right - kDKFloatMargin - side;
    return CGRectMake(x, minY + (maxY - minY) * fraction, side, side);
}

static void DKFloatSavePosition(UIView *button, UIWindow *window) {
    CGFloat side = CGRectGetHeight(button.bounds);
    UIEdgeInsets insets = window.safeAreaInsets;
    CGFloat minY = insets.top + kDKFloatMargin;
    CGFloat maxY = MAX(minY + 1.0, window.bounds.size.height - insets.bottom - kDKFloatMargin - side);
    double fraction = MIN(MAX((CGRectGetMinY(button.frame) - minY) / (maxY - minY), 0.0), 1.0);
    BOOL left = button.center.x < window.bounds.size.width / 2.0;
    [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithFormat:@"%@:%.3f", left ? @"left" : @"right", fraction]
                                            forKey:DKKeySpeedFloatPosition];
}

#pragma mark - 交互

static void DKFloatShowPrompt(UIView *button, double speed) {
    BOOL normal = DKSpeedEqual(speed, 1.0);
    BOOL keep = DKPrefBool(DKKeySpeedFloatForce);
    DKPromptContent *content = [DKPromptContent new];
    content.icon = [UIImage systemImageNamed:@"speedometer" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold]];
    content.title = normal ? @"已恢复正常速度播放"
                           : [NSString stringWithFormat:@"已切换至 %@ 倍速播放", DKSpeedStoredText(speed)];
    content.subtitle = normal ? ((keep || DKPrefBool(DKKeySpeedForce)) ? @"后续视频按正常速度播放" : @"仅当前视频生效")
                              : (keep ? @"后续视频保持此倍速" : @"仅当前视频生效");
    content.tone = DKPromptToneSuccess;
    UIWindowScene *scene = DKPromptSceneForResponder(button);
    // 连续点按只留最新一条。
    DKPromptDismissOwner(kDKFloatPromptOwner, scene);
    DKPromptPostResult(content, scene, kDKFloatPromptOwner);
}

@interface DKSpeedFloatHandler : NSObject
@property (nonatomic) CGPoint panOrigin;
@end

static DKSpeedFloatView *gDKFloatButton;
static BOOL gDKFloatVisible;

@implementation DKSpeedFloatHandler

- (void)tapped:(UITapGestureRecognizer *)gesture {
    AWEDPlayerSpeedController *controller = DKSpeedCurrentController();
    if (!DKSpeedControllerAdjustable(controller)) return;
    NSArray<NSNumber *> *speeds = DKSpeedFloatSpeeds();
    double current = [controller playbackRate];
    NSUInteger index = [speeds indexOfObjectPassingTest:^BOOL(NSNumber *speed, __unused NSUInteger i, __unused BOOL *stop) {
        return DKSpeedEqual(speed.doubleValue, current);
    }];
    double next = (index == NSNotFound ? speeds.firstObject : speeds[(index + 1) % speeds.count]).doubleValue;
    DKSpeedSelect(controller, next);

    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    UIView *button = gesture.view;
    button.transform = CGAffineTransformMakeScale(0.88, 0.88);
    [UIView animateWithDuration:0.35 delay:0.0 usingSpringWithDamping:0.5 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ button.transform = CGAffineTransformIdentity; } completion:nil];
    DKFloatShowPrompt(button, next);
}

- (void)panned:(UIPanGestureRecognizer *)gesture {
    UIView *button = gesture.view;
    UIWindow *window = button.window;
    if (!window) return;
    switch (gesture.state) {
        case UIGestureRecognizerStateBegan:
            self.panOrigin = button.center;
            break;
        case UIGestureRecognizerStateChanged: {
            CGPoint offset = [gesture translationInView:window];
            button.center = CGPointMake(self.panOrigin.x + offset.x, self.panOrigin.y + offset.y);
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            DKFloatSavePosition(button, window);
            CGRect target = DKFloatFrameInWindow(window);
            [UIView animateWithDuration:0.4 delay:0.0 usingSpringWithDamping:0.75 initialSpringVelocity:0.0
                                options:UIViewAnimationOptionAllowUserInteraction
                             animations:^{ button.frame = target; } completion:nil];
            break;
        }
        default:
            break;
    }
}

@end

static DKSpeedFloatView *DKFloatButton(void) {
    if (gDKFloatButton) return gDKFloatButton;
    static DKSpeedFloatHandler *handler;
    handler = [DKSpeedFloatHandler new];
    CGFloat side = DKFloatSide();
    DKSpeedFloatView *button = [[DKSpeedFloatView alloc] initWithFrame:CGRectMake(0.0, 0.0, side, side)];
    button.hidden = YES;
    button.isAccessibilityElement = YES;
    button.accessibilityLabel = @"倍速";
    button.accessibilityTraits = UIAccessibilityTraitButton;
    [button addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:handler action:@selector(tapped:)]];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:handler action:@selector(panned:)]];
    gDKFloatButton = button;
    return button;
}

void DKSpeedFloatSync(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKSpeedFloatSync(); });
        return;
    }
    AWEDPlayerSpeedController *controller = DKSpeedCurrentController();
    UIWindow *window = [controller view].window;
    BOOL show = DKPrefBool(DKKeySpeedFloat) && window && DKSpeedControllerAdjustable(controller);
    if (!show) {
        DKSpeedFloatView *button = gDKFloatButton;
        if (!button || (!gDKFloatVisible && button.hidden)) return;
        gDKFloatVisible = NO;
        button.userInteractionEnabled = NO;
        [UIView animateWithDuration:0.16 delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                         animations:^{ button.alpha = 0.0; }
                         completion:^(__unused BOOL finished) {
            if (!gDKFloatVisible) button.hidden = YES;
        }];
        return;
    }
    DKSpeedFloatView *button = DKFloatButton();
    BOOL wasVisible = gDKFloatVisible;
    gDKFloatVisible = YES;
    CGFloat side = DKFloatSide();
    BOOL sizeChanged = fabs(CGRectGetWidth(button.bounds) - side) > 0.5;
    if (button.window != window) {
        [window addSubview:button];
        button.frame = DKFloatFrameInWindow(window);
    } else if (!wasVisible || sizeChanged) {
        // 重新出现或尺寸变化时按记录位置归位；显示中未改尺寸不改位置，以免打断拖动。
        button.frame = DKFloatFrameInWindow(window);
        if (!wasVisible) [window bringSubviewToFront:button];
    }
    [button showIcon:DKSpeedFloatIconImage()];
    [button showAlpha:DKFloatAlpha()];
    [button showSpeed:[controller playbackRate]];
    button.userInteractionEnabled = YES;
    if (!wasVisible) {
        if (button.hidden) {
            button.alpha = 0.0;
            button.hidden = NO;
        }
        [UIView animateWithDuration:0.20 delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                         animations:^{ button.alpha = 1.0; }
                         completion:nil];
    }
}
