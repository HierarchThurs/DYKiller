// DKAvatarRing.xm — 视频右侧头像外轮廓（直播、限时日常、头像挂件等外环）的显示 / 隐藏 / 移除。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/runtime.h>

// 头像容器 → 所属头像元素（双弱引用），只在主线程读写。
static NSMapTable<UIView *, AWEPlayInteractionUserAvatarOptElementElement *> *gDKAvatarRingElements;
// 曾经淡出过外环：此后各布局点都按当前档位复核，切回其他档位时摘掉淡出。
static BOOL gDKAvatarRingFaded;

static DKDisplayMode DKAvatarRingMode(void) {
    return DKPrefDisplayMode(DKKeyAvatarRingDisplay);
}

#pragma mark - 外环部件

// 成员声明的类型是否为视图类；只读这类成员，不碰 id 与非视图对象。
static BOOL DKAvatarRingIvarHoldsView(Ivar ivar) {
    const char *type = ivar_getTypeEncoding(ivar);
    if (!type || strncmp(type, "@\"", 2) != 0) return NO;
    const char *name = type + 2;
    size_t length = strcspn(name, "<\"");
    if (length == 0) return NO;
    NSString *className = [[NSString alloc] initWithBytes:name length:length encoding:NSUTF8StringEncoding];
    Class cls = className ? NSClassFromString(className) : Nil;
    return cls && [cls isSubclassOfClass:UIView.class];
}

// 收集 owner 本类声明的视图成员；直接读成员，避开会懒创建视图的 getter。
static void DKAvatarRingCollectViews(id owner, NSMutableArray<UIView *> *views) {
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList([owner class], &count);
    for (unsigned int i = 0; i < count; i++) {
        if (!DKAvatarRingIvarHoldsView(ivars[i])) continue;
        UIView *view = object_getIvar(owner, ivars[i]);
        if (view && ![views containsObject:view]) [views addObject:view];
    }
    free(ivars);
}

// 外环控制器（激活信息的 outerRingPriority 为正）持有的视图即轮廓本体；本体持有、挂在本体之外的视图一并收集
// （直播标记的「直播」标签挂在头像按钮里）。包含头像按钮的视图属于头像本身，不算轮廓。
static NSArray<UIView *> *DKAvatarRingParts(AWEPlayInteractionUserAvatarOptElementElement *element) {
    NSMutableArray<UIView *> *bodies = [NSMutableArray array];
    for (id<AWEPlayInteractionUserAvatarControllerLifeCycleProtocol> controller in element.dispatchManager.controllerArray) {
        if (![controller respondsToSelector:@selector(activateInfo)]) continue;
        if (controller.activateInfo.outerRingPriority > 0) DKAvatarRingCollectViews(controller, bodies);
    }
    NSMutableArray<UIView *> *candidates = [bodies mutableCopy];
    for (UIView *body in bodies) DKAvatarRingCollectViews(body, candidates);

    UIButton *avatar = element.userAvatarContext.avatarPicAvatarButton;
    NSMutableArray<UIView *> *parts = [NSMutableArray array];
    for (UIView *view in candidates) {
        if (!avatar || ![avatar isDescendantOfView:view]) [parts addObject:view];
    }
    return parts;
}

static BOOL DKAvatarRingInsideOtherPart(UIView *part, NSArray<UIView *> *parts) {
    for (UIView *other in parts) {
        if (other != part && [part isDescendantOfView:other]) return YES;
    }
    return NO;
}

// 隐藏挂透明 mask：不改 hidden / alpha，宿主的显隐写入与轮廓自身的点击照常生效；
// mask 外扩一个自身尺寸，盖住画在边界外的环。
static void DKAvatarRingApply(AWEPlayInteractionUserAvatarOptElementElement *element) {
    BOOL hide = DKAvatarRingMode() == DKDisplayModeHide;
    if (!hide && !gDKAvatarRingFaded) return;
    if (hide) gDKAvatarRingFaded = YES;

    NSArray<UIView *> *parts = DKAvatarRingParts(element);
    for (UIView *part in parts) {
        if (DKAvatarRingInsideOtherPart(part, parts)) continue;
        DKAdjustFade(part, hide ? 0.0 : 1.0, part.bounds.size);
    }
}

// 外环部件在挂入头像容器、头像图或头像按钮后，接收方都会布局一次，在同一帧内补上淡出。
static void DKAvatarRingApplyInContainer(UIView *container) {
    AWEPlayInteractionUserAvatarOptElementElement *element = container ? [gDKAvatarRingElements objectForKey:container] : nil;
    if (element) DKAvatarRingApply(element);
}

#pragma mark - 刷新

// 先按现有激活信息认出外环旧赢家并重新仲裁（失去资格时原生 reset 拆除），再全量重判并布局新赢家。
static void DKAvatarRingRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKAvatarRingRefresh(); });
        return;
    }
    for (AWEPlayInteractionUserAvatarOptElementElement *element in gDKAvatarRingElements.objectEnumerator.allObjects) {
        [element updateAvatarMarkView];
        [element layoutElementView];
    }
}

#pragma mark - Hook

%hook AWEPlayInteractionUserAvatarActivateInfo

// 「移除」：外环信息拿不到显示资格，分发器按无外环仲裁；已生成的信息保持原值，供重新仲裁认出旧赢家。
- (void)setCanShow:(BOOL)canShow {
    %orig(canShow && !(self.outerRingPriority > 0 && DKAvatarRingMode() == DKDisplayModeRemove));
}

%end

%hook AWEPlayInteractionUserAvatarOptElementElement

- (void)layoutElementView {
    %orig;
    UIView *container = self.userAvatarContext.avatarPicContainerView;
    if (!container) return;
    if (!gDKAvatarRingElements) gDKAvatarRingElements = [NSMapTable weakToWeakObjectsMapTable];
    [gDKAvatarRingElements setObject:self forKey:container];
    DKAvatarRingApply(self);
}

%end

%hook AWEPlayInteractionUserProfileContainerView

- (void)layoutSubviews {
    %orig;
    DKAvatarRingApplyInContainer(self);
}

%end

%hook AWEPlayInteractionUserProfilePictureView

- (void)layoutSubviews {
    %orig;
    DKAvatarRingApplyInContainer(self.superview);
}

%end

%hook AWEButton

- (void)layoutSubviews {
    %orig;
    UIView *picture = self.superview;
    if ([picture isKindOfClass:%c(AWEPlayInteractionUserProfilePictureView)]) DKAvatarRingApplyInContainer(picture.superview);
}

%end

%ctor {
    %init;

    DKSettingsRegister(DKKeyAvatarRingDisplay, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyAvatarRingDisplay, @"头像外轮廓", @[ @"显示", @"隐藏", @"移除" ]);
        DKSettingsOnChange(item, ^{ DKAvatarRingRefresh(); });
        return DKSettingsWithInfo(item, @"直播环（含「直播」标签）、限时日常彩环、头像挂件等头像外轮廓。默认显示；"
                                        "隐藏只是看不见，头像大小与轮廓自身的点击不变；移除后按无轮廓处理，头像恢复常规大小与白边。");
    });
}
