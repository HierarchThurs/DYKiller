// DKPlaybackSpeed.xm — 倍速：跟踪当前播放器，强制模式下让选定倍速经抖音原生继承链延续到后续视频。

#import "DKPlaybackSpeed.h"
#import "DKSpeedFloatButton.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <objc/runtime.h>

NSString *const DKSpeedFloatDefaultList = @"0.75,1,1.25,1.5,2,3";
const NSUInteger DKSpeedFloatMaximumCount = 10;

static const NSUInteger kDKSpeedFractionDigits = 6;
static const double kDKSpeedTolerance = 1e-4;

static char kDKAppliedAwemeKey;   // 控制器上最近一次补齐过保持倍速的作品

static __weak AWEDPlayerSpeedController *gDKSpeedCurrent;
static BOOL gDKSpeedCurrentShown;
static NSHashTable<UIViewController *> *gDKSpeedOverlays;
static NSHashTable<AWEDPlayerSpeedController *> *gDKSpeedBound;

static AWEPlayInteractionViewController *DKSpeedInteraction(AWEDPlayerSpeedController *controller) {
    return [controller respondsToSelector:@selector(interactionController)] ? [controller interactionController] : nil;
}

// 独立清屏页自带原生倍速入口，其内部播放器仅继承持续倍速、不接管悬浮按钮。
static BOOL DKSpeedInPurePage(AWEDPlayerSpeedController *controller) {
    static Class pureClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ pureClass = NSClassFromString(@"AFDPureModePageContainerViewController"); });
    if (!pureClass) return NO;
    UIViewController *vc = [controller respondsToSelector:@selector(playerViewController)] ? [controller playerViewController] : nil;
    if (!vc) vc = DKSpeedInteraction(controller);
    if (vc) {
        for (UIViewController *cursor = vc; cursor; cursor = cursor.parentViewController) {
            if ([cursor isKindOfClass:pureClass]) return YES;
        }
        return NO;
    }
    for (UIResponder *responder = [controller view].nextResponder; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:pureClass]) return YES;
    }
    return NO;
}

static BOOL DKSpeedOverlayActive(void) {
    for (UIViewController *vc in gDKSpeedOverlays.allObjects) {
        if (vc.viewIfLoaded.window || vc.presentingViewController || vc.parentViewController) return YES;
    }
    return NO;
}

static void DKSpeedOverlayEnter(UIViewController *vc) {
    if (!vc || !DKPrefBool(DKKeySpeedFloat)) return;
    [gDKSpeedOverlays addObject:vc];
    DKSpeedFloatSync();
}

static void DKSpeedOverlayLeave(UIViewController *vc) {
    if (!vc || ![gDKSpeedOverlays containsObject:vc]) return;
    [gDKSpeedOverlays removeObject:vc];
    DKSpeedFloatSync();
}

static BOOL DKSpeedBelongsToInteraction(AWEPlayInteractionViewController *interaction) {
    AWEDPlayerSpeedController *controller = gDKSpeedCurrent;
    return controller && interaction && DKSpeedInteraction(controller) == interaction;
}

static BOOL DKSpeedHiddenByContext(AWEDPlayerSpeedController *controller) {
    if (!controller || DKSpeedOverlayActive()) return YES;
    AWEPlayInteractionViewController *interaction = DKSpeedInteraction(controller);
    return interaction && [interaction respondsToSelector:@selector(pureMode)] && [interaction pureMode];
}

BOOL DKSpeedEqual(double a, double b) {
    return fabs(a - b) < kDKSpeedTolerance;
}

static BOOL DKSpeedIsNormal(double speed) {
    return DKSpeedEqual(speed, 1.0);
}

#pragma mark - 档位

static double DKSpeedRounded(double speed) {
    double scale = pow(10.0, (double)kDKSpeedFractionDigits);
    return round(speed * scale) / scale;
}

NSNumber *DKSpeedParse(NSString *text, NSString **reason) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"^([0-9]+(\\.[0-9]*)?|\\.[0-9]+)$" options:0 error:NULL];
    });
    if (!trimmed.length || ![pattern firstMatchInString:trimmed options:0 range:NSMakeRange(0, trimmed.length)]) {
        if (reason) *reason = @"请输入数字";
        return nil;
    }
    double speed = DKSpeedRounded(trimmed.doubleValue);
    if (!(speed > 0.0) || !isfinite(speed)) {
        if (reason) *reason = @"倍速需大于 0";
        return nil;
    }
    return @(speed);
}

NSString *DKSpeedStoredText(double speed) {
    static NSNumberFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSNumberFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
        formatter.usesGroupingSeparator = NO;
        formatter.minimumIntegerDigits = 1;
        formatter.minimumFractionDigits = 0;
        formatter.maximumFractionDigits = kDKSpeedFractionDigits;
        formatter.roundingMode = NSNumberFormatterRoundHalfUp;
    });
    return [formatter stringFromNumber:@(DKSpeedRounded(speed))] ?: @"1";
}

NSString *DKSpeedDisplayText(double speed) {
    double rounded = DKSpeedRounded(speed);
    return rounded == floor(rounded) ? [NSString stringWithFormat:@"%.1fx", rounded]
                                     : [DKSpeedStoredText(rounded) stringByAppendingString:@"x"];
}

NSArray<NSNumber *> *DKSpeedFloatSpeeds(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:DKKeySpeedFloatList];
    NSMutableArray<NSNumber *> *speeds = [NSMutableArray array];
    for (NSString *part in [(stored.length ? stored : DKSpeedFloatDefaultList) componentsSeparatedByString:@","]) {
        NSNumber *speed = DKSpeedParse(part, NULL);
        if (speed && ![speeds containsObject:speed] && speeds.count < DKSpeedFloatMaximumCount) [speeds addObject:speed];
    }
    if (![speeds containsObject:@1.0]) [speeds insertObject:@1.0 atIndex:0];
    return speeds;
}

#pragma mark - 保持倍速

static BOOL DKSpeedAnyForceEnabled(void) {
    return DKPrefBool(DKKeySpeedForce) || (DKPrefBool(DKKeySpeedFloat) && DKPrefBool(DKKeySpeedFloatForce));
}

void DKSpeedClearStickyIfUnused(void) {
    if (!DKSpeedAnyForceEnabled()) [NSUserDefaults.standardUserDefaults removeObjectForKey:DKKeySpeedSticky];
}

// 持续生效开启时保持的倍速；两侧均未开或未保持返回 0。
static double DKSpeedSticky(void) {
    if (!DKSpeedAnyForceEnabled()) return 0;
    double speed = [NSUserDefaults.standardUserDefaults doubleForKey:DKKeySpeedSticky];
    return speed > 0.0 && isfinite(speed) && !DKSpeedIsNormal(speed) ? speed : 0;
}

// 选回 1.0x 一律清除保持；其余倍速仅在对应入口的持续生效开启时写入，未开启时保留原保持值。
static void DKSpeedRemember(double speed, BOOL keep) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (DKSpeedIsNormal(speed)) {
        [defaults removeObjectForKey:DKKeySpeedSticky];
        return;
    }
    if (keep) [defaults setDouble:speed forKey:DKKeySpeedSticky];
}

static BOOL DKSpeedAdjustable(AWEAwemeModel *aweme, NSString *referString) {
    Class panel = NSClassFromString(@"AWELongPressPanelSpeedViewModel");
    return aweme && [panel respondsToSelector:@selector(shouldShowSpeedControlWithAwemeModel:referString:)]
        && [panel shouldShowSpeedControlWithAwemeModel:aweme referString:referString];
}

BOOL DKSpeedControllerAdjustable(AWEDPlayerSpeedController *controller) {
    return controller && DKSpeedAdjustable(controller.awemeModel, [controller referString]);
}

// 与面板选倍速同一条下发路径：状态写进该场景的倍速管理器，速率下发到播放器。
static void DKSpeedApply(AWEDPlayerSpeedController *controller, double speed) {
    [[controller speedManager] setCurrentSpeed:speed];
    [controller setPlaybackRate:(float)speed];
}

void DKSpeedSelect(AWEDPlayerSpeedController *controller, double speed) {
    if (!controller) return;
    DKSpeedApply(controller, speed);
    DKSpeedRemember(speed, DKPrefBool(DKKeySpeedFloatForce));
    objc_setAssociatedObject(controller, &kDKAppliedAwemeKey, controller.awemeModel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 继承链没经过的起播（冷启动首条、从宫格或搜索进详情）：每个作品开始播放时补齐一次，之后的手动调整不再覆盖。
static void DKSpeedEnsureSticky(AWEDPlayerSpeedController *controller) {
    double sticky = DKSpeedSticky();
    AWEAwemeModel *aweme = controller.awemeModel;
    if (sticky <= 0 || !aweme || objc_getAssociatedObject(controller, &kDKAppliedAwemeKey) == aweme) return;
    objc_setAssociatedObject(controller, &kDKAppliedAwemeKey, aweme, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([controller isInLongPressSpeed] || !DKSpeedAdjustable(aweme, [controller referString])) return;
    if (DKSpeedEqual([controller playbackRate], sticky)) return;
    DKSpeedApply(controller, sticky);
}

AWEDPlayerSpeedController *DKSpeedCurrentController(void) {
    return gDKSpeedCurrentShown && !DKSpeedHiddenByContext(gDKSpeedCurrent) ? gDKSpeedCurrent : nil;
}

// 认定为当前作品：补齐一次持续倍速并接管悬浮按钮；独立清屏页的播放器只补齐倍速。
static void DKSpeedActivate(AWEDPlayerSpeedController *controller) {
    if (!controller) return;
    DKSpeedEnsureSticky(controller);
    if (DKSpeedInPurePage(controller)) return;
    gDKSpeedCurrent = controller;
    gDKSpeedCurrentShown = YES;
    DKSpeedFloatSync();
}

// 已绑定作品数据、属于该互动页的倍速控制器。
static AWEDPlayerSpeedController *DKSpeedBoundController(AWEPlayInteractionViewController *interaction) {
    if (!interaction) return nil;
    for (AWEDPlayerSpeedController *controller in gDKSpeedBound.allObjects) {
        if (DKSpeedInteraction(controller) == interaction) return controller;
    }
    return nil;
}

NSString *DKPlaybackSpeedStatus(void) {
    AWEDPlayerSpeedController *current = gDKSpeedCurrent;
    return [NSString stringWithFormat:@"当前控制器=%p 显示=%d 悬浮按钮可显示=%d 已登记=%lu\n", current, gDKSpeedCurrentShown,
        DKSpeedCurrentController() != nil, (unsigned long)gDKSpeedBound.allObjects.count];
}

#pragma mark - Hook

%hook AFDSpeedManager

// 换条时抖音按作用域决定是否继承上一条的倍速；强制模式下可调倍速的内容一律继承保持的倍速。
- (double)inheritedSpeedWhenSlideVerticallyWithAweme:(AWEAwemeModel *)aweme referString:(NSString *)referString {
    double speed = %orig;
    double sticky = DKSpeedSticky();
    return sticky > 0 && DKSpeedAdjustable(aweme, referString) ? sticky : speed;
}

- (double)inheritedSpeedWhenSlideHorizontallyWithAweme:(AWEAwemeModel *)aweme referString:(NSString *)referString {
    double speed = %orig;
    double sticky = DKSpeedSticky();
    return sticky > 0 && DKSpeedAdjustable(aweme, referString) ? sticky : speed;
}

%end

%hook AWELongPressPanelSpeedViewModel

- (void)speedControlModelClick:(double)speed {
    %orig;
    DKSpeedRemember(speed, DKPrefBool(DKKeySpeedForce));
}

%end

%hook AWEDPlayerSpeedController

// 冷启动首条为图文时收不到起播回调，互动页出现与数据绑定的先后也不固定（首条为视频时先出现后绑定）：
// 尚无当前作品时，绑定数据后视图已在窗口内即认定。
- (void)setData:(id)data {
    %orig;
    [gDKSpeedBound addObject:self];
    __weak AWEDPlayerSpeedController *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        AWEDPlayerSpeedController *controller = weakSelf;
        if (!gDKSpeedCurrent && [controller view].window) DKSpeedActivate(controller);
    });
}

- (void)onPlayerPlay:(id)player ifPlay:(BOOL)play {
    %orig;
    if (play) DKSpeedActivate(self);
}

- (void)setPlaybackRate:(float)rate {
    %orig;
    if (self == gDKSpeedCurrent) DKSpeedFloatSync();
}

- (void)viewWillAppear {
    %orig;
    if (self != gDKSpeedCurrent) return;
    gDKSpeedCurrentShown = YES;
    DKSpeedFloatSync();
}

- (void)viewWillDisappear {
    %orig;
    if (self != gDKSpeedCurrent) return;
    gDKSpeedCurrentShown = NO;
    DKSpeedFloatSync();
}

%end

%group DKSpeedInteractionHooks
%hook AWEPlayInteractionViewController

// 互动页出现在窗口内即其作品为当前作品：覆盖模态或缩放转场中首帧起播早于入窗、从其他页面返回，以及冷启动首条收不到起播回调。
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (self.viewIfLoaded.window) DKSpeedActivate(DKSpeedBoundController(self));
}

- (void)setPureMode:(BOOL)pureMode {
    %orig;
    if (DKSpeedBelongsToInteraction(self)) DKSpeedFloatSync();
}

- (void)setPureMode:(BOOL)pureMode animateDuration:(double)duration {
    %orig;
    if (DKSpeedBelongsToInteraction(self)) DKSpeedFloatSync();
}

%end
%end

%group DKSpeedCommentOverlayHooks
%hook AWECommentContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKSpeedOverlayEnter(self);
}

// 半屏切全屏会重挂同一控制器并触发 viewDidDisappear:，仅在视图离开窗口时恢复悬浮按钮。
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (!self.viewIfLoaded.window) DKSpeedOverlayLeave(self);
}

%end
%end

%group DKSpeedLongPressOverlayHooks
%hook AWEVideoLongPressPanelViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKSpeedOverlayEnter(self);
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (!self.viewIfLoaded.window) DKSpeedOverlayLeave(self);
}

%end
%end

%ctor {
    gDKSpeedOverlays = [NSHashTable weakObjectsHashTable];
    gDKSpeedBound = [NSHashTable weakObjectsHashTable];
    %init;
    if (NSClassFromString(@"AWEPlayInteractionViewController")) { %init(DKSpeedInteractionHooks); }
    if (NSClassFromString(@"AWECommentContainerViewController")) { %init(DKSpeedCommentOverlayHooks); }
    if (NSClassFromString(@"AWEVideoLongPressPanelViewController")) { %init(DKSpeedLongPressOverlayHooks); }
    DKSettingsRegister(DKKeySpeedForce, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeySpeedForce, @"原生倍速持续生效",
            @"开启后，在抖音长按面板选定的倍速会持续保持到后续视频，直到在面板或悬浮按钮选回 1.0x。"
            @"直播、单图等抖音不提供倍速的内容不受影响。关闭后恢复抖音原生：面板选定的倍速只对当前视频生效。"), ^{
            DKSpeedClearStickyIfUnused();
        });
    });
}
