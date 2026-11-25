// DKAudioVisualizer.xm — 悬浮玻璃底栏的实时音频可视化：能量选源、流式衰减与实心层绘制。

#import "DKAudioVisualizer.h"
#import "DKAudioLevels.h"
#import "DKAudioTap.h"
#import "DKGlassGuard.h"
#import "DKGlassTabBar.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - 尺寸

// 顶部条落在胶囊顶边直线段上，各形态条根均与玻璃轮廓外切。
static const CGFloat kDKTopWidth = 4.0, kDKTopMin = 4.0, kDKTopMax = 34.0;
static const NSUInteger kDKTopCount = 32;

static const CGFloat kDKCapsuleWidth = 3.0, kDKCapsuleMin = 3.0, kDKCapsuleMax = 24.0;
static const NSUInteger kDKCapsuleCount = 96;

static const CGFloat kDKPlusWidth = 3.0, kDKPlusMin = 3.0, kDKPlusMax = 16.0;
static const NSUInteger kDKPlusCount = 28;

// 电平包络时间常数（快升慢降）。
static const NSTimeInterval kDKAttackTau = 0.035, kDKDecayTau = 0.240;
static const NSTimeInterval kDKReduceMotionAttackTau = 0.20, kDKReduceMotionDecayTau = 0.60;

// 随电平映射透明度。
static const CGFloat kDKAlphaBase = 0.28, kDKAlphaSpan = 0.55;
static const CGFloat kDKReduceTransparencyBase = 0.55, kDKReduceTransparencySpan = 0.40;

static const NSTimeInterval kDKIdleSeconds = 0.25;   // 多久没回调算"停了"
static const NSTimeInterval kDKFadeDuration = 0.30;
static const CGFloat kDKFluidResample = 3.0;         // 流体形态按条数的几倍重采样轮廓

// 与 DKKeyAudioVizPosition 的取值一一对应，顺序即设置对话框里的顺序。
typedef NS_ENUM(NSInteger, DKVizMode) {
    DKVizModeOff = 0,
    DKVizModeTop,            // ① 胶囊上方水平
    DKVizModeCapsuleRing,    // ② 胶囊整栏环绕
    DKVizModePlusRing,       // ③ 圆键环绕
};

#pragma mark - 状态

@interface DKAudioVisualizerDriver : NSObject
- (void)tick:(CADisplayLink *)link;
@end

// 一根条子的落位：轮廓上的锚点 + 让它的伸展方向对准外法向的旋转角。
typedef struct {
    CGPoint anchor;
    CGFloat rotation;
} DKVizAnchor;

static UIView *gHost = nil;
static CAShapeLayer *gFluidLayer = nil;
static NSMutableArray<CALayer *> *gBars = nil;
static CADisplayLink *gLink = nil;
static DKAudioVisualizerDriver *gDriver = nil;

static DKVizMode gMode = DKVizModeOff;
static BOOL gFluid = NO;
static BOOL gVisible = NO;
static CFTimeInterval gLastTimestamp = 0;

// 布局产物。gCount 为 0 表示还没建起来。
static NSUInteger gCount = 0;
static DKVizAnchor *gAnchors = NULL;
static float *gU = NULL;          // 每根条对应的频段位置 0…1（0 = 最低频）
static float *gLevels = NULL;     // 当前显示的电平
static float *gTargets = NULL;
static float *gBands = NULL;
static CGFloat gBarWidth = 0, gBarMin = 0, gBarMax = 0;
// 上次布局用的几何签名，变了才重建。
static CGRect gCapsuleFrame = CGRectNull;
static CGRect gPlusFrame = CGRectNull;

#pragma mark - 开关

static DKVizMode DKVizCurrentMode(void) {
    if (!DKGlassOSAvailable()) return DKVizModeOff;
    NSInteger position = DKPrefInteger(DKKeyAudioVizPosition);
    if (position < DKVizModeOff || position > DKVizModePlusRing) return DKVizModeOff;
    return (DKVizMode)position;
}

#pragma mark - 轮廓参数化

// 胶囊外轮廓参数化：从顶部中点顺时针起算，使低频落在正上方。
static void DKVizCapsulePoint(CGRect rect, CGFloat radius, CGFloat s,
                              CGPoint *point, CGPoint *normal) {
    CGFloat halfStraight = CGRectGetWidth(rect) / 2.0 - radius;
    CGFloat arc = (CGFloat)M_PI * radius;
    CGFloat straight = CGRectGetWidth(rect) - 2.0 * radius;
    CGFloat a = halfStraight, b = a + arc, c = b + straight, d = c + arc;
    CGFloat top = CGRectGetMinY(rect), bottom = CGRectGetMaxY(rect);

    if (s < a) {
        *point = CGPointMake(CGRectGetMidX(rect) + s, top);
        *normal = CGPointMake(0, -1);
    } else if (s < b) {
        CGFloat angle = -(CGFloat)M_PI_2 + (s - a) / radius;
        CGPoint center = CGPointMake(CGRectGetMaxX(rect) - radius, top + radius);
        *normal = CGPointMake(cos(angle), sin(angle));
        *point = CGPointMake(center.x + radius * normal->x, center.y + radius * normal->y);
    } else if (s < c) {
        *point = CGPointMake(CGRectGetMaxX(rect) - radius - (s - b), bottom);
        *normal = CGPointMake(0, 1);
    } else if (s < d) {
        CGFloat angle = (CGFloat)M_PI_2 + (s - c) / radius;
        CGPoint center = CGPointMake(CGRectGetMinX(rect) + radius, top + radius);
        *normal = CGPointMake(cos(angle), sin(angle));
        *point = CGPointMake(center.x + radius * normal->x, center.y + radius * normal->y);
    } else {
        *point = CGPointMake(CGRectGetMinX(rect) + radius + (s - d), top);
        *normal = CGPointMake(0, -1);
    }
}

static void DKVizCirclePoint(CGPoint center, CGFloat radius, CGFloat perimeter, CGFloat s,
                             CGPoint *point, CGPoint *normal) {
    CGFloat angle = -(CGFloat)M_PI_2 + (s / perimeter) * 2.0 * (CGFloat)M_PI;
    *normal = CGPointMake(cos(angle), sin(angle));
    *point = CGPointMake(center.x + radius * normal->x, center.y + radius * normal->y);
}

// 让图层的伸展方向（本地 -Y）对准外法向：R(θ)·(0,−1) = (sinθ, −cosθ) = (nx, ny)。
static CGFloat DKVizRotationForNormal(CGPoint normal) {
    return atan2(normal.x, -normal.y);
}

#pragma mark - 布局

static void DKVizFreeGeometry(void) {
    free(gAnchors); gAnchors = NULL;
    free(gU);       gU = NULL;
    free(gLevels);  gLevels = NULL;
    free(gTargets); gTargets = NULL;
    free(gBands);   gBands = NULL;
    gCount = 0;
}

static BOOL DKVizAllocGeometry(NSUInteger count) {
    DKVizFreeGeometry();
    gAnchors = (DKVizAnchor *)calloc(count, sizeof(DKVizAnchor));
    gU = (float *)calloc(count, sizeof(float));
    gLevels = (float *)calloc(count, sizeof(float));
    gTargets = (float *)calloc(count, sizeof(float));
    gBands = (float *)calloc(DKAudioLevelsBandCount(), sizeof(float));
    if (!gAnchors || !gU || !gLevels || !gTargets || !gBands) {
        DKVizFreeGeometry();
        return NO;
    }
    gCount = count;
    return YES;
}

// 环绕：沿周长等距布点，u 按距顶部中点较短弧长归一化（顶低频、底高频）。
static void DKVizBuildRing(NSUInteger count, CGFloat perimeter,
                           void (^pointAt)(CGFloat s, CGPoint *point, CGPoint *normal)) {
    for (NSUInteger k = 0; k < count; k++) {
        CGFloat s = (k + 0.5) * perimeter / count;
        CGPoint point = CGPointZero, normal = CGPointZero;
        pointAt(s, &point, &normal);
        gAnchors[k] = (DKVizAnchor){ point, DKVizRotationForNormal(normal) };
        gU[k] = (float)(MIN(s, perimeter - s) / (perimeter / 2.0));
    }
}

static void DKVizBuildTop(CGRect capsule) {
    CGFloat radius = MIN(CGRectGetHeight(capsule), CGRectGetWidth(capsule)) / 2.0;
    CGFloat width = CGRectGetWidth(capsule) - 2.0 * radius;      // 只占顶边直线段
    CGFloat gap = (width - kDKTopCount * kDKTopWidth) / (kDKTopCount - 1);
    for (NSUInteger k = 0; k < kDKTopCount; k++) {
        CGFloat x = CGRectGetMinX(capsule) + radius + k * (kDKTopWidth + gap) + kDKTopWidth / 2.0;
        gAnchors[k] = (DKVizAnchor){ CGPointMake(x, CGRectGetMinY(capsule)), 0.0 };
        // 低频居中对称。
        gU[k] = (float)(fabs((double)k - (kDKTopCount - 1) / 2.0) / ((kDKTopCount - 1) / 2.0));
    }
}

static void DKVizRebuildLayers(void) {
    for (CALayer *bar in gBars) [bar removeFromSuperlayer];
    [gBars removeAllObjects];
    [gFluidLayer removeFromSuperlayer];
    gFluidLayer = nil;
    if (!gHost) return;

    UIColor *color = [UIColor.labelColor resolvedColorWithTraitCollection:gHost.traitCollection];
    if (gFluid) {
        gFluidLayer = [CAShapeLayer layer];
        gFluidLayer.fillColor = [color colorWithAlphaComponent:kDKAlphaBase + kDKAlphaSpan * 0.35].CGColor;
        gFluidLayer.actions = @{ @"path": NSNull.null, @"fillColor": NSNull.null };
        [gHost.layer addSublayer:gFluidLayer];
        return;
    }
    for (NSUInteger k = 0; k < gCount; k++) {
        CALayer *bar = [CALayer layer];
        bar.backgroundColor = color.CGColor;
        bar.cornerRadius = gBarWidth / 2.0;
        bar.anchorPoint = CGPointMake(0.5, 1.0);
        bar.bounds = CGRectMake(0, 0, gBarWidth, gBarMin);
        bar.position = gAnchors[k].anchor;
        bar.affineTransform = CGAffineTransformMakeRotation(gAnchors[k].rotation);
        bar.opacity = kDKAlphaBase;
        bar.actions = @{ @"bounds": NSNull.null, @"opacity": NSNull.null,
                         @"position": NSNull.null, @"transform": NSNull.null };
        [gHost.layer addSublayer:bar];
        [gBars addObject:bar];
    }
}

static void DKVizTeardown(void) {
    DKAudioTapSetLiveMeteringEnabled(NO);
    [gLink invalidate];
    gLink = nil;
    gDriver = nil;
    [gHost removeFromSuperview];
    gHost = nil;
    gFluidLayer = nil;
    [gBars removeAllObjects];
    DKVizFreeGeometry();
    gMode = DKVizModeOff;
    gVisible = NO;
    gCapsuleFrame = CGRectNull;
    gPlusFrame = CGRectNull;
    DKAudioLevelsReset();
}

#pragma mark - 逐帧

static void DKVizApplyBars(void) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat span = UIAccessibilityIsReduceTransparencyEnabled() ? kDKReduceTransparencySpan : kDKAlphaSpan;
    CGFloat base = UIAccessibilityIsReduceTransparencyEnabled() ? kDKReduceTransparencyBase : kDKAlphaBase;
    for (NSUInteger k = 0; k < gBars.count; k++) {
        CGFloat level = gLevels[k];
        CALayer *bar = gBars[k];
        // 改 bounds 而非 transform 缩放，避免端头圆角被压扁。
        bar.bounds = CGRectMake(0, 0, gBarWidth, gBarMin + (gBarMax - gBarMin) * level);
        bar.opacity = (float)(base + span * level);
    }
    [CATransaction commit];
}

// 流体形态：按条数的若干倍重采样轮廓，电平在条与条之间插值，再用二次贝塞尔的中点法收成平滑闭合路径。
static void DKVizApplyFluid(CGRect capsule, CGRect plus) {
    if (!gFluidLayer || gCount == 0) return;
    NSUInteger samples = (NSUInteger)(gCount * kDKFluidResample);
    CGMutablePathRef path = CGPathCreateMutable();

    if (gMode == DKVizModeTop) {
        CGFloat radius = MIN(CGRectGetHeight(capsule), CGRectGetWidth(capsule)) / 2.0;
        CGFloat left = CGRectGetMinX(capsule) + radius;
        CGFloat width = CGRectGetWidth(capsule) - 2.0 * radius;
        CGFloat baseline = CGRectGetMinY(capsule);
        CGPathMoveToPoint(path, NULL, left, baseline);
        CGPoint previous = CGPointZero;
        for (NSUInteger k = 0; k < gCount; k++) {
            CGPoint current = CGPointMake(left + (k + 0.5) * width / gCount,
                                          baseline - (gBarMin + (gBarMax - gBarMin) * gLevels[k]));
            if (k == 0) CGPathAddLineToPoint(path, NULL, current.x, current.y);
            else CGPathAddQuadCurveToPoint(path, NULL, previous.x, previous.y,
                                           (previous.x + current.x) / 2.0, (previous.y + current.y) / 2.0);
            previous = current;
        }
        CGPathAddLineToPoint(path, NULL, previous.x, previous.y);
        CGPathAddLineToPoint(path, NULL, left + width, baseline);
        CGPathCloseSubpath(path);
    } else {
        BOOL capsuleRing = gMode == DKVizModeCapsuleRing;
        CGFloat radius = capsuleRing ? MIN(CGRectGetHeight(capsule), CGRectGetWidth(capsule)) / 2.0
                                     : CGRectGetHeight(plus) / 2.0;
        CGFloat perimeter = capsuleRing
            ? 2.0 * (CGRectGetWidth(capsule) - 2.0 * radius) + 2.0 * (CGFloat)M_PI * radius
            : 2.0 * (CGFloat)M_PI * radius;
        // 胶囊环绕时 plus 可能是 CGRectNull（拍摄键被其他插件移除），别去取它的中点。
        CGPoint center = capsuleRing ? CGPointZero
                                     : CGPointMake(CGRectGetMidX(plus), CGRectGetMidY(plus));

        CGPoint first = CGPointZero, previous = CGPointZero;
        for (NSUInteger j = 0; j <= samples; j++) {
            NSUInteger index = j % samples;
            CGFloat s = (index + 0.5) * perimeter / samples;
            CGPoint point = CGPointZero, normal = CGPointZero;
            if (capsuleRing) DKVizCapsulePoint(capsule, radius, s, &point, &normal);
            else DKVizCirclePoint(center, radius, perimeter, s, &point, &normal);

            CGFloat position = (CGFloat)index * gCount / samples;
            NSUInteger low = (NSUInteger)position;
            CGFloat frac = position - low;
            CGFloat level = gLevels[low % gCount] * (1.0 - frac) + gLevels[(low + 1) % gCount] * frac;
            CGFloat length = gBarMin + (gBarMax - gBarMin) * level;
            CGPoint outer = CGPointMake(point.x + normal.x * length, point.y + normal.y * length);

            if (j == 0) { first = outer; previous = outer; CGPathMoveToPoint(path, NULL, outer.x, outer.y); }
            else {
                CGPathAddQuadCurveToPoint(path, NULL, previous.x, previous.y,
                                          (previous.x + outer.x) / 2.0, (previous.y + outer.y) / 2.0);
                previous = outer;
            }
        }
        CGPathAddQuadCurveToPoint(path, NULL, previous.x, previous.y,
                                  (previous.x + first.x) / 2.0, (previous.y + first.y) / 2.0);
        CGPathCloseSubpath(path);
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gFluidLayer.path = path;
    [CATransaction commit];
    CGPathRelease(path);
}

static void DKVizSetVisible(BOOL visible) {
    if (visible == gVisible || !gHost) return;
    gVisible = visible;
    [UIView animateWithDuration:kDKFadeDuration animations:^{ gHost.alpha = visible ? 1.0 : 0.0; }];
}

@implementation DKAudioVisualizerDriver

- (void)tick:(CADisplayLink *)link {
    if (gCount == 0 || !gHost) return;
    NSTimeInterval dt = gLastTimestamp > 0 ? link.timestamp - gLastTimestamp : 1.0 / 60.0;
    gLastTimestamp = link.timestamp;
    if (dt <= 0 || dt > 0.5) dt = 1.0 / 60.0;

    BOOL active = DKAudioTapHasRecentAudio(kDKIdleSeconds);
    DKVizSetVisible(active);

    if (!DKAudioLevelsSampleBands(gBands, dt)) {
        memset(gTargets, 0, gCount * sizeof(float));
    } else {
        DKAudioLevelsResample(gBands, gU, gTargets, (uint32_t)gCount);
        DKAudioLevelsSpatialSmooth(gTargets, (uint32_t)gCount);
    }

    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    DKAudioLevelsSmooth(gLevels, gTargets, (uint32_t)gCount, dt,
                        reduceMotion ? kDKReduceMotionAttackTau : kDKAttackTau,
                        reduceMotion ? kDKReduceMotionDecayTau : kDKDecayTau);

    // 停了且已经全部落回静止态时，把帧率降下来空转，不再写图层。
    BOOL settled = !active;
    if (settled) {
        for (NSUInteger k = 0; k < gCount; k++) {
            if (gLevels[k] > 0.002f) { settled = NO; break; }
        }
    }
    link.preferredFrameRateRange = settled ? CAFrameRateRangeMake(8, 15, 10)
                                           : CAFrameRateRangeMake(30, 60, 60);
    if (settled) return;

    if (gFluid) DKVizApplyFluid(gCapsuleFrame, gPlusFrame);
    else DKVizApplyBars();
}

@end

#pragma mark - 挂载

void DKAudioVisualizerLayout(UIView *douyinBar) {
    if (!DKGlassOSAvailable()) {
        if (gHost) DKVizTeardown();
        return;
    }
    DKVizMode mode = DKVizCurrentMode();
    UIView *platter = DKGlassPlatterCurrent();
    UIView *plusKey = DKGlassPlusKeyCurrent();
    // 三个位置都以玻璃胶囊/圆键为基准，悬浮玻璃底栏关着时整体不成立。
    if (mode == DKVizModeOff || !douyinBar || !platter) {
        if (gHost) DKVizTeardown();
        return;
    }

    CGRect capsule = [platter convertRect:platter.bounds toView:douyinBar];
    CGRect plus = plusKey && !plusKey.isHidden ? plusKey.frame : CGRectNull;
    if (mode == DKVizModePlusRing && CGRectIsNull(plus)) {
        if (gHost) DKVizTeardown();
        return;
    }
    BOOL fluid = DKPrefInteger(DKKeyAudioVizStyle) != 0;
    DKAudioTapSetLiveMeteringEnabled(YES);

    if (!gHost) {
        gHost = [[UIView alloc] initWithFrame:douyinBar.bounds];
        gHost.userInteractionEnabled = NO;
        gHost.clipsToBounds = NO;      // 条子要长到底栏外面去
        gHost.alpha = 0.0;
        gBars = [NSMutableArray array];
        gVisible = NO;
    }
    // 挂在玻璃下方，使条根与玻璃边缘无缝衔接。
    UIView *glass = DKGlassBarHostCurrent();
    if (gHost.superview != douyinBar) {
        if (glass.superview == douyinBar) [douyinBar insertSubview:gHost belowSubview:glass];
        else [douyinBar addSubview:gHost];
    } else if (glass.superview == douyinBar &&
               [douyinBar.subviews indexOfObjectIdenticalTo:gHost] >
               [douyinBar.subviews indexOfObjectIdenticalTo:glass]) {
        [douyinBar insertSubview:gHost belowSubview:glass];
    }
    if (!CGRectEqualToRect(gHost.frame, douyinBar.bounds)) gHost.frame = douyinBar.bounds;

    // 从 UIWindowScene 取系统深浅色真值（抖音将 window 固定为浅色）。
    UIUserInterfaceStyle style = douyinBar.window.windowScene.traitCollection.userInterfaceStyle;
    BOOL styleChanged = style != UIUserInterfaceStyleUnspecified &&
                        gHost.overrideUserInterfaceStyle != style;
    if (styleChanged) gHost.overrideUserInterfaceStyle = style;

    BOOL geometryChanged = mode != gMode || fluid != gFluid ||
        !CGRectEqualToRect(capsule, gCapsuleFrame) || !CGRectEqualToRect(plus, gPlusFrame);
    if (!geometryChanged && !styleChanged) return;

    gCapsuleFrame = capsule;
    gPlusFrame = plus;

    if (geometryChanged) {
        gMode = mode;
        gFluid = fluid;
        CGFloat capsuleRadius = MIN(CGRectGetHeight(capsule), CGRectGetWidth(capsule)) / 2.0;
        BOOL built = NO;
        switch (mode) {
            case DKVizModeTop:
                gBarWidth = kDKTopWidth; gBarMin = kDKTopMin; gBarMax = kDKTopMax;
                if ((built = DKVizAllocGeometry(kDKTopCount))) DKVizBuildTop(capsule);
                break;
            case DKVizModeCapsuleRing: {
                gBarWidth = kDKCapsuleWidth; gBarMin = kDKCapsuleMin; gBarMax = kDKCapsuleMax;
                if (!(built = DKVizAllocGeometry(kDKCapsuleCount))) break;
                CGFloat perimeter = 2.0 * (CGRectGetWidth(capsule) - 2.0 * capsuleRadius) +
                                    2.0 * (CGFloat)M_PI * capsuleRadius;
                DKVizBuildRing(kDKCapsuleCount, perimeter, ^(CGFloat s, CGPoint *p, CGPoint *n) {
                    DKVizCapsulePoint(capsule, capsuleRadius, s, p, n);
                });
                break;
            }
            case DKVizModePlusRing: {
                gBarWidth = kDKPlusWidth; gBarMin = kDKPlusMin; gBarMax = kDKPlusMax;
                if (!(built = DKVizAllocGeometry(kDKPlusCount))) break;
                CGFloat radius = CGRectGetHeight(plus) / 2.0;
                CGFloat perimeter = 2.0 * (CGFloat)M_PI * radius;
                CGPoint center = CGPointMake(CGRectGetMidX(plus), CGRectGetMidY(plus));
                DKVizBuildRing(kDKPlusCount, perimeter, ^(CGFloat s, CGPoint *p, CGPoint *n) {
                    DKVizCirclePoint(center, radius, perimeter, s, p, n);
                });
                break;
            }
            default:
                break;
        }
        // 分配失败时整体拆除，避免脏几何签名导致后续早退。
        if (!built) { DKVizTeardown(); return; }
    }
    DKVizRebuildLayers();

    if (!gLink) {
        gDriver = [[DKAudioVisualizerDriver alloc] init];
        gLink = [CADisplayLink displayLinkWithTarget:gDriver selector:@selector(tick:)];
        gLink.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
        gLastTimestamp = 0;
        [gLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

#pragma mark - 设置项注册

// 已安装音频 tap 时按设置即时启停；首次安装仍需重启生效。
static void DKAudioVisualizerPreferenceDidChange(void) {
    if (DKAudioTapIsInstalled()) DKAudioTapSetEnabled(DKAudioSamplingWanted());
}

%ctor {
    DKSettingsRegister(DKKeyAudioVizPosition, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyAudioVizPosition, @"可视化位置",
                                                 @[ @"关闭", @"胶囊上方水平", @"胶囊整栏环绕", @"拍摄圆键环绕" ]);
        DKSettingsOnChange(item, ^{ DKAudioVisualizerPreferenceDidChange(); });
        return DKSettingsNeedsRestart(DKSettingsWithInfo(item,
            @"在悬浮玻璃底栏周围画随声音跳动的实时频谱，需开启「悬浮玻璃底栏」；选「关闭」不显示。移除拍摄按钮后「拍摄圆键环绕」不显示。"));
    });
    DKSettingsRegister(DKKeyAudioVizStyle, ^AWESettingItemModel *{
        return DKSettingsWithInfo(DKMakeChoice(DKKeyAudioVizStyle, @"可视化形态", @[ @"离散条", @"连续流体" ]),
            @"频谱的画法：离散条为一根根独立的竖条，连续流体为一条平滑起伏的轮廓。");
    });
}
