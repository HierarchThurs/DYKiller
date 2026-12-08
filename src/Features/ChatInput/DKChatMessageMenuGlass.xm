// DKChatMessageMenuGlass.xm — 聊天消息长按面板与展开表情面板的液态玻璃，跟随「聊天页液态玻璃」与抖音深浅色。

#import "DKChatMessageMenuGlass.h"
#import "DKChatGlassStore.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <objc/runtime.h>

static const CGFloat kDKChatMenuCornerRadius = 16.0;
static const CGFloat kDKChatMenuDefaultFadeHeight = 24.0;

static NSHashTable<AWEIMEmojiReplyMenuView *> *gDKChatMessageMenus;

// 视图圆角、小三角显隐、展开表情底部渐隐蒙版及图标原着色的状态，关闭时还原。
static char kDKChatMenuCornerStateKey;
static char kDKChatMenuHiddenStateKey;
static char kDKChatMenuFadeMaskKey;
static char kDKChatMenuIconStateKey;

@interface DKChatMenuCornerState : NSObject
@property (nonatomic) CGFloat radius;
@property (nonatomic, copy) CALayerCornerCurve curve;
@end
@implementation DKChatMenuCornerState
@end

// forceTemplate 时 UIImageView setImage: 把写入的图转模板渲染，nativeImage 记宿主原图、installedImage 记转换结果。
@interface DKChatMenuIconState : NSObject
@property (nonatomic, strong) UIColor *tintColor;
@property (nonatomic) BOOL forceTemplate;
@property (nonatomic, strong) UIImage *nativeImage;
@property (nonatomic, strong) UIImage *installedImage;
@end
@implementation DKChatMenuIconState
@end

static BOOL DKChatMenuGlassEnabled(void) {
    return DKGlassOSAvailable() && DKPrefBool(DKKeyChatInputGlass);
}

static BOOL DKChatMenuIsLightTheme(UIView *view) {
    Class manager = %c(AWEUIThemeManager);
    if (manager && [manager respondsToSelector:@selector(isLightTheme)]) {
        return [manager isLightTheme];
    }
    UIUserInterfaceStyle style = view.window.windowScene.traitCollection.userInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = view.traitCollection.userInterfaceStyle;
    return style != UIUserInterfaceStyleDark;
}

static UIColor *DKChatMenuLightInkColor(void) {
    return [UIColor colorWithRed:0x16 / 255.0 green:0x18 / 255.0 blue:0x23 / 255.0 alpha:0.85];
}

static AWEIMEmojiReplyMenuView *DKChatMenuOwnerForView(UIView *view) {
    Class menuClass = %c(AWEIMEmojiReplyMenuView);
    for (UIView *node = view.superview; menuClass && node; node = node.superview) {
        if ([node isKindOfClass:menuClass]) return (AWEIMEmojiReplyMenuView *)node;
    }
    return nil;
}

#pragma mark - 可复位外观

static void DKChatMenuApplyCorner(UIView *view, CGFloat radius) {
    if (!view) return;
    if (!objc_getAssociatedObject(view, &kDKChatMenuCornerStateKey)) {
        DKChatMenuCornerState *state = [DKChatMenuCornerState new];
        state.radius = view.layer.cornerRadius;
        state.curve = view.layer.cornerCurve;
        objc_setAssociatedObject(view, &kDKChatMenuCornerStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (view.layer.cornerRadius != radius) view.layer.cornerRadius = radius;
    if (![view.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) {
        view.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

static void DKChatMenuRestoreCorner(UIView *view) {
    DKChatMenuCornerState *state = view ? objc_getAssociatedObject(view, &kDKChatMenuCornerStateKey) : nil;
    if (!state) return;
    view.layer.cornerRadius = state.radius;
    if (state.curve) view.layer.cornerCurve = state.curve;
    objc_setAssociatedObject(view, &kDKChatMenuCornerStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKChatMenuHideView(UIView *view) {
    if (!view) return;
    if (!objc_getAssociatedObject(view, &kDKChatMenuHiddenStateKey)) {
        objc_setAssociatedObject(view, &kDKChatMenuHiddenStateKey, @(view.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!view.hidden) view.hidden = YES;
}

static void DKChatMenuRestoreHidden(UIView *view) {
    NSNumber *saved = view ? objc_getAssociatedObject(view, &kDKChatMenuHiddenStateKey) : nil;
    if (!saved) return;
    view.hidden = saved.boolValue;
    objc_setAssociatedObject(view, &kDKChatMenuHiddenStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 展开表情面板不滚动，把底部渐隐蒙版挂在 panel 自身，随尺寸同步且滚动不漂移。
static void DKChatMenuSyncEmoticonPanel(AWEIMEmoticonReplyPanelView *panel, BOOL enabled) {
    if (!panel) return;
    UIView *gradient = [panel respondsToSelector:@selector(gradientView)] ? panel.gradientView : nil;
    CAGradientLayer *mask = objc_getAssociatedObject(panel, &kDKChatMenuFadeMaskKey);
    if (!enabled) {
        if (mask && panel.layer.mask == mask) panel.layer.mask = nil;
        objc_setAssociatedObject(panel, &kDKChatMenuFadeMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKChatMenuRestoreHidden(gradient);
        return;
    }
    DKChatMenuHideView(gradient);
    CGRect bounds = panel.bounds;
    if (CGRectIsEmpty(bounds)) return;
    if (panel.layer.mask && panel.layer.mask != mask) return;
    if (!mask) {
        mask = [CAGradientLayer layer];
        mask.startPoint = CGPointMake(0.5, 0.0);
        mask.endPoint = CGPointMake(0.5, 1.0);
        mask.colors = @[
            (id)UIColor.blackColor.CGColor,
            (id)UIColor.blackColor.CGColor,
            (id)UIColor.clearColor.CGColor,
        ];
        objc_setAssociatedObject(panel, &kDKChatMenuFadeMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat height = CGRectGetHeight(bounds);
    CGFloat fadeHeight = gradient && CGRectGetHeight(gradient.frame) > 1.0
        ? CGRectGetHeight(gradient.frame) : kDKChatMenuDefaultFadeHeight;
    CGFloat stop = height > fadeHeight ? (height - fadeHeight) / height : 0.0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = bounds;
    mask.locations = @[ @0.0, @(stop), @1.0 ];
    if (panel.layer.mask != mask) panel.layer.mask = mask;
    [CATransaction commit];
}

// 图标改用 ink 着色；forceTemplate 时当前图与之后异步写入的图都转模板渲染。
static void DKChatMenuInkIcon(UIImageView *icon, UIColor *ink, BOOL forceTemplate) {
    if (!icon || !ink) return;
    DKChatMenuIconState *state = objc_getAssociatedObject(icon, &kDKChatMenuIconStateKey);
    if (!state) {
        state = [DKChatMenuIconState new];
        state.tintColor = icon.tintColor;
        objc_setAssociatedObject(icon, &kDKChatMenuIconStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.forceTemplate = forceTemplate;
    UIImage *image = icon.image;
    if (forceTemplate && image && image != state.installedImage) icon.image = image;
    if (![icon.tintColor isEqual:ink]) icon.tintColor = ink;
}

static void DKChatMenuRestoreIcon(UIImageView *icon) {
    DKChatMenuIconState *state = icon ? objc_getAssociatedObject(icon, &kDKChatMenuIconStateKey) : nil;
    if (!state) return;
    objc_setAssociatedObject(icon, &kDKChatMenuIconStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    icon.tintColor = state.tintColor;
    if (state.installedImage && icon.image == state.installedImage) icon.image = state.nativeImage;
}

// 表情栏中「更多」按钮是模板图、表情是原图：浅色玻璃下只给模板图着墨色。
static void DKChatMenuSyncEmoticonCell(AWEIMEmoticonReplyPanelCollectionViewCell *cell) {
    UIImageView *icon = [cell respondsToSelector:@selector(iconView)] ? cell.iconView : nil;
    if (!icon) return;
    AWEIMEmojiReplyMenuView *menu = DKChatMenuOwnerForView(cell);
    BOOL ink = icon.image.renderingMode == UIImageRenderingModeAlwaysTemplate
        && menu && DKChatMenuGlassEnabled() && DKChatMenuIsLightTheme(menu);
    if (ink) {
        DKChatMenuInkIcon(icon, DKChatMenuLightInkColor(), NO);
    } else {
        DKChatMenuRestoreIcon(icon);
    }
}

#pragma mark - 同步与还原

static void DKChatMenuRestore(AWEIMEmojiReplyMenuView *menu) API_AVAILABLE(ios(26.0)) {
    [DKChatGlassStore removeStoreForOwner:menu];
    DKChatMenuRestoreCorner(menu.bgView);
    DKChatMenuRestoreCorner(menu.bubbleView);
    DKChatMenuRestoreHidden(menu.triangleView);
    DKChatMenuSyncEmoticonPanel(menu.emoticonPanelView, NO);
}

static void DKChatMenuSync(AWEIMEmojiReplyMenuView *menu) {
    if (!NSThread.isMainThread || !menu) return;
    if (@available(iOS 26.0, *)) {
        [gDKChatMessageMenus addObject:menu];
        if (!DKChatMenuGlassEnabled()) {
            DKChatMenuRestore(menu);
            return;
        }
        UIView *bgView = menu.bgView;
        UIView *bubbleView = menu.bubbleView;
        if (!bgView) return;

        DKChatGlassStore *store = [DKChatGlassStore storeForOwner:menu create:YES];
        if (store.syncing) return;

        UIUserInterfaceStyle style = DKChatMenuIsLightTheme(menu)
            ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
        [store beginWithClear:DKPrefBool(DKKeyChatInputGlassClear) style:style];
        [store clearBackingOfView:bgView];
        [store clearShadowOfView:bgView];
        if (bubbleView) [store clearBackingOfView:bubbleView];
        UIVisualEffectView *glass = [store pinGlassFor:bgView in:bgView shape:DKChatGlassShapeRounded
                                                radius:kDKChatMenuCornerRadius interactive:YES
                                           constraints:^NSArray<NSLayoutConstraint *> *(UIView *view) {
            return @[
                [view.topAnchor constraintEqualToAnchor:bgView.topAnchor],
                [view.bottomAnchor constraintEqualToAnchor:bgView.bottomAnchor],
                [view.leadingAnchor constraintEqualToAnchor:bgView.leadingAnchor],
                [view.trailingAnchor constraintEqualToAnchor:bgView.trailingAnchor],
            ];
        }];
        [store end];

        if (glass && CGRectIsEmpty(glass.frame) && !CGRectIsEmpty(bgView.bounds)) {
            [UIView performWithoutAnimation:^{
                [bgView layoutIfNeeded];
            }];
        }

        DKChatMenuApplyCorner(bgView, kDKChatMenuCornerRadius);
        DKChatMenuApplyCorner(bubbleView, kDKChatMenuCornerRadius);
        DKChatMenuHideView(menu.triangleView);
        DKChatMenuSyncEmoticonPanel(menu.emoticonPanelView, YES);
    }
}

void DKChatMessageMenuGlassRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKChatMessageMenuGlassRefresh(); });
        return;
    }
    for (AWEIMEmojiReplyMenuView *menu in gDKChatMessageMenus.allObjects) {
        DKChatMenuSync(menu);
    }
}

#pragma mark - Hook

%group DKChatMessageMenuGlassHooks

%hook AWEIMEmojiReplyMenuView

- (void)p_showMenuWithContext:(AWEIMEmojiReplyMenuViewContext *)context isNormal:(BOOL)isNormal {
    if (DKChatMenuGlassEnabled() && [context respondsToSelector:@selector(setForceLightStyle:)]) {
        context.forceLightStyle = DKChatMenuIsLightTheme(self);
    }
    %orig;
    DKChatMenuSync(self);
}

- (void)addEmoticonPanelView {
    %orig;
    if (DKChatMenuGlassEnabled()) DKChatMenuSyncEmoticonPanel(self.emoticonPanelView, YES);
}

- (void)emoticonPanelViewShow:(BOOL)show animated:(BOOL)animated {
    %orig;
    if (DKChatMenuGlassEnabled()) DKChatMenuSyncEmoticonPanel(self.emoticonPanelView, YES);
}

%end

%hook AWEIMEmoticonReplyPanelView

- (void)layoutSubviews {
    %orig;
    if (!NSThread.isMainThread || !DKChatMenuOwnerForView(self)) return;
    DKChatMenuSyncEmoticonPanel(self, DKChatMenuGlassEnabled());
}

%end

%hook AWEIMEmoticonReplyPanelCollectionViewCell

- (void)configWithViewModel:(id)viewModel {
    %orig;
    if (NSThread.isMainThread) DKChatMenuSyncEmoticonCell(self);
}

- (void)didMoveToWindow {
    %orig;
    if (NSThread.isMainThread && self.window) DKChatMenuSyncEmoticonCell(self);
}

%end

// 浅色面板的服务端操作图标未必是深色，统一转模板图并取文字色，与标题同色。
%hook AWEIMEmojiReplyMenuViewCell

- (void)configWithMenuItem:(AWEIMCustomMenuModel *)menuItem forceLightStyle:(BOOL)forceLightStyle useDimmedSelectionStyle:(BOOL)useDimmedSelectionStyle {
    DKChatMenuRestoreIcon(self.imageView);
    %orig;
    if (forceLightStyle && DKChatMenuGlassEnabled()) {
        DKChatMenuInkIcon(self.imageView, self.textLabel.textColor, YES);
    }
}

%end

%hook UIImageView

- (void)setImage:(UIImage *)image {
    DKChatMenuIconState *state = objc_getAssociatedObject(self, &kDKChatMenuIconStateKey);
    if (state.forceTemplate) {
        state.nativeImage = image;
        if (image.renderingMode != UIImageRenderingModeAlwaysTemplate) {
            image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        state.installedImage = image;
    }
    %orig(image);
}

%end

%end

%ctor {
    gDKChatMessageMenus = [NSHashTable weakObjectsHashTable];
    if (DKGlassOSAvailable() && %c(AWEIMEmojiReplyMenuView)) {
        %init(DKChatMessageMenuGlassHooks);
    }
}
