// DKHideFollowButton.xm — 头像下方「关注(+)」按钮的三档显隐，移除时标记以便切换档位时精准还原。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/runtime.h>

static char kDKFollowBtnHiddenByDK;   // 标记：此 + 由本功能隐藏，供切换档位时精准还原

static NSHashTable<UIView *> *gDKFollowButtons;

static void DKFollowButtonApply(UIView *view) {
    DKDisplayMode mode = DKPrefDisplayMode(DKKeyFollowButtonDisplay);
    DKAdjustFade(view, mode == DKDisplayModeHide ? 0.0 : 1.0, CGSizeZero);

    if (mode == DKDisplayModeRemove) {
        if (!view.hidden) {
            view.hidden = YES;
            objc_setAssociatedObject(view, &kDKFollowBtnHiddenByDK, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if (objc_getAssociatedObject(view, &kDKFollowBtnHiddenByDK)) {
        view.hidden = NO;
        objc_setAssociatedObject(view, &kDKFollowBtnHiddenByDK, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void DKFollowButtonRefresh(void) {
    for (UIView *view in gDKFollowButtons.allObjects) DKFollowButtonApply(view);
}

%hook AWEPlayInteractionFollowPromptView

- (void)layoutSubviews {
    %orig;
    if (!gDKFollowButtons) gDKFollowButtons = [NSHashTable weakObjectsHashTable];
    [gDKFollowButtons addObject:self];
    DKFollowButtonApply(self);
}

%end

#pragma mark - 设置项注册

%ctor {
    DKSettingsRegister(DKKeyFollowButtonDisplay, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyFollowButtonDisplay, @"关注按钮", @[ @"显示", @"隐藏", @"移除" ]);
        DKSettingsOnChange(item, ^{ DKFollowButtonRefresh(); });
        return DKSettingsWithInfo(item, @"默认显示；隐藏只隐藏头像下方的关注入口，仍可点击；移除不显示、不可点击，与已关注作者时一致。");
    });
}
