// DKFriendCleanSendMessage.xm — 作品右侧头像下方「私信」图标精简。
// 移除拦截显示闸门与展示入口，隐藏时对 sendMessageView 挂透明 mask，设置恢复时按闸门重判展示。

#import "DouyinHeaders.h"
#import "DKFriendClean.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

// 弱表（已见的控制器），只在主线程读写。
static NSHashTable *gDKSendMessageControllers;

static void DKSendMessageTrack(AWEPlayInteractionUserAvatarSendMsgController *controller) {
    if (!controller) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKSendMessageTrack(controller); });
        return;
    }
    if (!gDKSendMessageControllers) gDKSendMessageControllers = [NSHashTable weakObjectsHashTable];
    [gDKSendMessageControllers addObject:controller];
}

static DKDisplayMode DKSendMessageMode(void) {
    return DKPrefDisplayMode(DKKeyFriendSendMessageMode);
}

static UIView *DKSendMessageView(AWEPlayInteractionUserAvatarSendMsgController *controller) {
    UIView *view = [controller respondsToSelector:@selector(sendMessageView)] ? controller.sendMessageView : nil;
    return [view isKindOfClass:UIView.class] ? view : nil;
}

static void DKSendMessageApply(AWEPlayInteractionUserAvatarSendMsgController *controller) {
    UIView *view = DKSendMessageView(controller);
    if (view) DKAdjustFade(view, DKSendMessageMode() == DKDisplayModeShow ? 1.0 : 0.0, view.bounds.size);
}

void DKFriendCleanSendMessageRefresh(void) {
    BOOL removed = DKSendMessageMode() == DKDisplayModeRemove;
    for (AWEPlayInteractionUserAvatarSendMsgController *controller in gDKSendMessageControllers.allObjects) {
        if (removed) {
            if ([controller respondsToSelector:@selector(hideSendMessageView)]) [controller hideSendMessageView];
            continue;
        }
        UIView *view = DKSendMessageView(controller);
        if (!view || view.isHidden || !view.superview) {
            id model = [controller respondsToSelector:@selector(userAvatarContext)] ? controller.userAvatarContext.model : nil;
            if (model && [controller respondsToSelector:@selector(shouldShowSendMessageView:)] &&
                [controller shouldShowSendMessageView:model]) {
                [controller showSendMessageViewWithAnimation:NO];
            }
        }
        DKSendMessageApply(controller);
    }
}

NSString *DKFriendCleanSendMessageStatus(void) {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"已见私信图标控制器=%lu\n", (unsigned long)gDKSendMessageControllers.allObjects.count];
    for (AWEPlayInteractionUserAvatarSendMsgController *controller in gDKSendMessageControllers.allObjects) {
        UIView *view = DKSendMessageView(controller);
        if (!view.window) continue;
        [out appendFormat:@"  私信图标 hidden=%d alpha=%.2f 淡出=%.2f frame=%@\n", view.isHidden, view.alpha,
            DKAdjustFadeFactor(view), NSStringFromCGRect([view convertRect:view.bounds toView:nil])];
    }
    return out;
}

%hook AWEPlayInteractionUserAvatarSendMsgController

- (BOOL)shouldShowSendMessageView:(id)model {
    BOOL show = %orig;
    DKSendMessageTrack(self);
    return show && DKSendMessageMode() != DKDisplayModeRemove;
}

- (void)showSendMessageViewWithAnimation:(BOOL)animated {
    if (DKSendMessageMode() == DKDisplayModeRemove) return;
    %orig;
    DKSendMessageTrack(self);
    DKSendMessageApply(self);
}

%end
