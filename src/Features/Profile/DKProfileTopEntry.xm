// DKProfileTopEntry.xm — 个人主页顶栏的 DYKiller 齿轮入口：放在原生侧栏菜单按钮左侧，镜像其圆底与明暗图标，跟随吸顶与主题同步。

#import "DouyinHeaders.h"
#import "DKProfileSettingsEntry.h"

#import <objc/runtime.h>

@interface DKProfileTopEntryButton : UIButton
@property (nonatomic, strong) UIView *disc;
@property (nonatomic, strong) UIImageView *lightGear;
@property (nonatomic, strong) UIImageView *darkGear;
@end

@implementation DKProfileTopEntryButton
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _disc = [UIView new];
    _disc.userInteractionEnabled = NO;
    [self addSubview:_disc];
    _lightGear = [UIImageView new];
    _lightGear.contentMode = UIViewContentModeScaleAspectFit;
    _lightGear.tintColor = UIColor.whiteColor;
    [self addSubview:_lightGear];
    _darkGear = [UIImageView new];
    _darkGear.contentMode = UIViewContentModeScaleAspectFit;
    _darkGear.tintColor = DKProfileEntryInkColor();
    [self addSubview:_darkGear];
    DKProfileEntryConfigureButton(self);
    return self;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [super pointInside:point withEvent:event] || CGRectContainsPoint(self.disc.frame, point);
}
@end

static char kDKProfileTopEntryButtonKey;
// 顶栏平台的侧栏菜单条目（弱引用），只在主线程读写。
static NSHashTable<AWEProfileNavMoreFuncItemController *> *gDKProfileTopEntryMenus;
static const CGFloat kDKProfileTopEntryGap = 12.0;

static BOOL DKProfileTopEntryIsVisible(UIView *view, UIView *container) {
    return [view isKindOfClass:UIView.class] && view.superview == container
        && !view.hidden && view.alpha > 0.01 && !CGRectIsEmpty(view.bounds);
}

// 侧栏菜单按钮是含 AWELeftSideBarEntranceView 的 UIButton，返回其中的入口视图。
static UIView *DKProfileTopEntryMenuEntrance(UIView *view) {
    if (![view isKindOfClass:UIButton.class]) return nil;
    Class entranceClass = objc_getClass("AWELeftSideBarEntranceView");
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:entranceClass]) return child;
    }
    return nil;
}

static NSArray<UIImageView *> *DKProfileTopEntryMenuIcons(UIView *entrance) {
    NSMutableArray<UIImageView *> *icons = [NSMutableArray arrayWithCapacity:2];
    for (UIView *view in entrance.subviews) {
        if ([view isKindOfClass:UIImageView.class] && !CGRectIsEmpty(view.bounds)
            && CGRectGetWidth(view.bounds) < CGRectGetWidth(entrance.bounds)) [icons addObject:(UIImageView *)view];
    }
    return icons;
}

static void DKProfileTopEntryMirrorIcon(UIImageView *gear, UIImageView *source, UIView *menu) {
    CGRect frame = [source convertRect:source.bounds toView:menu];
    gear.image = DKProfileEntryGearImage(source.bounds.size);
    gear.frame = frame;
    gear.hidden = source.hidden || source.superview.hidden;
    gear.alpha = source.alpha * source.superview.alpha;
}

// 在菜单所在容器的 [leftEdge, rightEdge] 区间右端放入口，镜像菜单的圆底与明暗双图标；放不下或缺样式源时返回 nil。
static DKProfileTopEntryButton *DKProfileTopEntryMirror(DKProfileTopEntryButton *button, UIView *menu, UIView *entrance,
                                                        CGFloat leftEdge, CGFloat rightEdge) {
    CGRect frame = menu.frame;
    frame.origin.x = rightEdge - kDKProfileTopEntryGap - CGRectGetWidth(frame);
    if (CGRectGetMinX(frame) < leftEdge + kDKProfileTopEntryGap) return nil;

    UIView *disc = nil;
    for (UIView *view in menu.subviews) {
        if (view.class == UIView.class && view.layer.cornerRadius > 0.0) {
            disc = view;
            break;
        }
    }
    NSArray<UIImageView *> *icons = DKProfileTopEntryMenuIcons(entrance);
    if (!disc || icons.count != 2) return nil;

    if (!button) button = [[DKProfileTopEntryButton alloc] initWithFrame:frame];
    if (button.superview != menu.superview) [menu.superview addSubview:button];
    button.frame = frame;
    button.alpha = menu.alpha;
    button.accessibilityLabel = DKProfileEntryTitle();
    button.disc.frame = [disc convertRect:disc.bounds toView:menu];
    button.disc.layer.cornerRadius = disc.layer.cornerRadius;
    button.disc.backgroundColor = disc.backgroundColor;
    button.disc.hidden = disc.hidden;
    button.disc.alpha = disc.alpha;
    DKProfileTopEntryMirrorIcon(button.lightGear, icons[0], menu);
    DKProfileTopEntryMirrorIcon(button.darkGear, icons[1], menu);
    return button;
}

#pragma mark - 顶栏平台

// 侧栏菜单直接作为条目挂进普通或吸顶容器，吸顶切换时菜单按钮整体迁移；入口与菜单按钮关联，
// 随它进入当前容器，并避让同容器内的其它可见条目（中线右侧算右侧条目，左侧算左侧条目）。
// 容器空白处的触摸穿透到下层，子视图照常命中，入口不需要接管命中。
static void DKProfileTopEntrySyncPlatformMenu(AWEProfileNavMoreFuncItemController *controller) {
    if (!NSThread.isMainThread || ![controller respondsToSelector:@selector(moreFuncItemView)]) return;
    UIButton *menu = controller.moreFuncItemView;
    if (![menu isKindOfClass:UIButton.class]) return;
    [gDKProfileTopEntryMenus addObject:controller];
    UIView *container = menu.superview;
    UIView *entrance = DKProfileTopEntryMenuEntrance(menu);
    DKProfileTopEntryButton *button = objc_getAssociatedObject(menu, &kDKProfileTopEntryButtonKey);
    DKProfileTopEntryButton *placed = nil;
    if (DKProfileEntryInTopBar() && entrance
        && [container isKindOfClass:objc_getClass("AWEProfileNavigationPlatformV2ContainerView")]
        && [controller isCurrentUser] && DKProfileTopEntryIsVisible(menu, container)) {
        CGFloat middle = CGRectGetMidX(container.bounds);
        CGFloat leftEdge = CGRectGetMinX(container.bounds);
        CGFloat rightEdge = CGRectGetMinX(menu.frame);
        for (UIView *view in container.subviews) {
            if (view == menu || view == button || !DKProfileTopEntryIsVisible(view, container)) continue;
            if (CGRectGetMidX(view.frame) > middle) rightEdge = MIN(rightEdge, CGRectGetMinX(view.frame));
            else leftEdge = MAX(leftEdge, CGRectGetMaxX(view.frame));
        }
        placed = DKProfileTopEntryMirror(button, menu, entrance, leftEdge, rightEdge);
    }
    if (!placed) [button removeFromSuperview];
    if (placed != button) objc_setAssociatedObject(menu, &kDKProfileTopEntryButtonKey, placed, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - 刷新

void DKProfileTopEntryRefresh(void) {
    for (AWEProfileNavMoreFuncItemController *controller in gDKProfileTopEntryMenus.allObjects) {
        DKProfileTopEntrySyncPlatformMenu(controller);
    }
}

%group DKProfileTopEntryThemeHooks
%hook AWEProfileNavMoreFuncItemController
- (void)onThemeChange:(BOOL)light {
    %orig;
    DKProfileTopEntrySyncPlatformMenu(self);
}

- (void)navigationThemeDidChangeWithIsLightTheme:(BOOL)light {
    %orig;
    DKProfileTopEntrySyncPlatformMenu(self);
}
%end
%end

// 吸顶切换：菜单按钮迁入当前容器后应用外观。布局变化：协调器把条目挂好并定位后同步其中的侧栏菜单。
%group DKProfileTopEntryPlatformHooks
%hook AWEProfileNavMoreFuncItemController
- (void)applyItemDisplayMode:(unsigned long long)mode {
    %orig;
    DKProfileTopEntrySyncPlatformMenu(self);
}
%end

%hook AWEProfileNavigationPlatformV2ContainerCoordinator
- (void)applyItemLayouts:(NSArray *)itemLayouts {
    %orig;
    for (id source in self.itemSourceByNavigationType.allValues) {
        if ([source isKindOfClass:%c(AWEProfileNavMoreFuncItemController)]) DKProfileTopEntrySyncPlatformMenu(source);
    }
}
%end
%end

static BOOL DKProfileTopEntryHasVoidMethod(Class cls, SEL selector, const char *argument) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    char result[8], encoding[8];
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, encoding, sizeof(encoding));
    return strcmp(result, @encode(void)) == 0 && strcmp(encoding, argument) == 0;
}

%ctor {
    gDKProfileTopEntryMenus = [NSHashTable weakObjectsHashTable];
    Class menuClass = %c(AWEProfileNavMoreFuncItemController);
    if (DKProfileTopEntryHasVoidMethod(menuClass, @selector(onThemeChange:), @encode(BOOL))
        && DKProfileTopEntryHasVoidMethod(menuClass, @selector(navigationThemeDidChangeWithIsLightTheme:), @encode(BOOL))) {
        %init(DKProfileTopEntryThemeHooks);
    }
    Class coordinatorClass = %c(AWEProfileNavigationPlatformV2ContainerCoordinator);
    if (DKProfileTopEntryHasVoidMethod(menuClass, @selector(applyItemDisplayMode:), @encode(unsigned long long))
        && [menuClass instancesRespondToSelector:@selector(moreFuncItemView)]
        && [menuClass instancesRespondToSelector:@selector(isCurrentUser)]
        && DKProfileTopEntryHasVoidMethod(coordinatorClass, @selector(applyItemLayouts:), @encode(id))
        && [coordinatorClass instancesRespondToSelector:@selector(itemSourceByNavigationType)]) {
        %init(DKProfileTopEntryPlatformHooks);
    }
}
