// DKMessageCleanTopBar.xm — 消息页顶栏各槽位的显示 / 隐藏 / 移除。
// 移除在 canShowInNaviBar 返回 NO（侧边栏组件每次调用会创建视图，须先走 %orig）；右二搜索依赖右一加号作锚，
// 加号移除且右一无其他可用候选时将右二提至右一。隐藏对入口视图挂透明 mask。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKMessageClean.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/runtime.h>

typedef NS_ENUM(NSInteger, DKMessageNaviItem) {
    DKMessageNaviItemNone = 0,
    DKMessageNaviItemSideBar,
    DKMessageNaviItemSlot,
    DKMessageNaviItemSearch,
    DKMessageNaviItemPlus,
};

static char kDKMessageNaviItemKey;
static NSHashTable<AWEIMMessageTabNaviBarComponent *> *gDKMessageNaviBars;
static NSHashTable<UIView *> *gDKMessageNaviViews;

static NSString *DKMessageNaviKey(DKMessageNaviItem item) {
    switch (item) {
        case DKMessageNaviItemSideBar: return DKKeyMessageSideBarMode;
        case DKMessageNaviItemSlot: return DKKeyMessageSlotMode;
        case DKMessageNaviItemSearch: return DKKeyMessageSearchMode;
        case DKMessageNaviItemPlus: return DKKeyMessagePlusMode;
        default: return nil;
    }
}

static NSString *DKMessageNaviName(DKMessageNaviItem item) {
    switch (item) {
        case DKMessageNaviItemSideBar: return @"左侧栏";
        case DKMessageNaviItemSlot: return @"装扮商店";
        case DKMessageNaviItemSearch: return @"搜索图标";
        case DKMessageNaviItemPlus: return @"加号";
        default: return @"-";
    }
}

static DKDisplayMode DKMessageNaviMode(DKMessageNaviItem item) {
    NSString *key = DKMessageNaviKey(item);
    return key ? DKPrefDisplayMode(key) : DKDisplayModeShow;
}

static DKMessageNaviItem DKMessageNaviItemForProvider(id provider) {
    if ([provider isKindOfClass:%c(AWEIMMessageTabSideBarButtonComponent)]) return DKMessageNaviItemSideBar;
    if ([provider isKindOfClass:%c(AWEIMMessageTabNavBarResourceSlotComponentV2)] ||
        [provider isKindOfClass:%c(AWEIMMessageTabNavBarResourceSlotComponent)]) return DKMessageNaviItemSlot;
    if ([provider isKindOfClass:%c(AWEIMMessageTabSearchComponent)]) return DKMessageNaviItemSearch;
    if ([provider isKindOfClass:%c(AWEIMMessageTabPlusButtonComponent)]) return DKMessageNaviItemPlus;
    return DKMessageNaviItemNone;
}

static BOOL DKMessageNaviRemoved(DKMessageNaviItem item) {
    return DKMessageNaviMode(item) == DKDisplayModeRemove;
}

// 隐藏与移除都不绘制入口；移除时入口本就不在导航栏上，mask 只作兜底。
static void DKMessageNaviApplyView(UIView *view) {
    DKMessageNaviItem item = (DKMessageNaviItem)[objc_getAssociatedObject(view, &kDKMessageNaviItemKey) integerValue];
    DKAdjustFade(view, DKMessageNaviMode(item) == DKDisplayModeShow ? 1.0 : 0.0, view.bounds.size);
}

static void DKMessageNaviPromoteSearch(AWEIMMessageTabNaviBarComponent *bar) {
    if (!DKMessageNaviRemoved(DKMessageNaviItemPlus)) return;
    if (![bar respondsToSelector:@selector(rightFirstBtnComponents)] ||
        ![bar respondsToSelector:@selector(setRightFirstBtnComponents:)]) return;
    for (id component in bar.rightFirstBtnComponents) {
        if (DKMessageNaviItemForProvider(component) == DKMessageNaviItemPlus) continue;
        if ([component respondsToSelector:@selector(canShowInNaviBar)] && [component canShowInNaviBar]) return;
    }
    NSArray *second = bar.rightSecondBtnComponents;
    if (!second.count) return;
    bar.rightFirstBtnComponents = second;
    bar.rightSecondBtnComponents = @[];
}

void DKMessageCleanTopBarRefresh(void) {
    for (AWEIMMessageTabNaviBarComponent *bar in gDKMessageNaviBars.allObjects) {
        if ([bar respondsToSelector:@selector(reloadNaviBarButtons)]) [bar reloadNaviBarButtons];
    }
    for (UIView *view in gDKMessageNaviViews.allObjects) DKMessageNaviApplyView(view);
}

static NSString *DKMessageNaviSlotText(NSArray *components) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (id component in components) [names addObject:NSStringFromClass([component class])];
    return names.count ? [names componentsJoinedByString:@", "] : @"空";
}

NSString *DKMessageCleanTopBarStatus(void) {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"已见导航栏组件=%lu\n", (unsigned long)gDKMessageNaviBars.allObjects.count];
    for (AWEIMMessageTabNaviBarComponent *bar in gDKMessageNaviBars.allObjects) {
        if (![bar respondsToSelector:@selector(rightFirstBtnComponents)]) continue;
        [out appendFormat:@"  右一=[%@]\n  右二=[%@]\n",
            DKMessageNaviSlotText(bar.rightFirstBtnComponents), DKMessageNaviSlotText(bar.rightSecondBtnComponents)];
    }
    for (UIView *view in gDKMessageNaviViews.allObjects) {
        DKMessageNaviItem item = (DKMessageNaviItem)[objc_getAssociatedObject(view, &kDKMessageNaviItemKey) integerValue];
        [out appendFormat:@"  %@ %@ 在窗口=%d frame=%@ 淡出=%.2f\n", DKMessageNaviName(item), NSStringFromClass(view.class),
            view.window != nil, NSStringFromCGRect([view convertRect:view.bounds toView:nil]), DKAdjustFadeFactor(view)];
    }
    return out;
}

%hook AWEIMMessageTabNaviBarComponent

- (void)p_resolveButtonComponent {
    %orig;
    DKMessageNaviPromoteSearch(self);
}

- (id)p_getCustomNaviButtonViewFromProvider:(id)provider {
    id view = %orig;
    DKMessageNaviItem item = DKMessageNaviItemForProvider(provider);
    if (item != DKMessageNaviItemNone && [view isKindOfClass:UIView.class]) {
        objc_setAssociatedObject(view, &kDKMessageNaviItemKey, @(item), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gDKMessageNaviViews) gDKMessageNaviViews = [NSHashTable weakObjectsHashTable];
        [gDKMessageNaviViews addObject:view];
    }
    return view;
}

- (void)p_layoutNaviButtons {
    %orig;
    if (!gDKMessageNaviBars) gDKMessageNaviBars = [NSHashTable weakObjectsHashTable];
    [gDKMessageNaviBars addObject:self];
    for (UIView *view in gDKMessageNaviViews.allObjects) DKMessageNaviApplyView(view);
}

%end

%hook AWEIMMessageTabSideBarButtonComponent

- (BOOL)canShowInNaviBar {
    BOOL show = %orig;
    return show && !DKMessageNaviRemoved(DKMessageNaviItemSideBar);
}

%end

%hook AWEIMMessageTabNavBarResourceSlotComponentV2

- (BOOL)canShowInNaviBar {
    BOOL show = %orig;
    return show && !DKMessageNaviRemoved(DKMessageNaviItemSlot);
}

%end

%hook AWEIMMessageTabNavBarResourceSlotComponent

- (BOOL)canShowInNaviBar {
    BOOL show = %orig;
    return show && !DKMessageNaviRemoved(DKMessageNaviItemSlot);
}

%end

%hook AWEIMMessageTabSearchComponent

- (BOOL)canShowInNaviBar {
    BOOL show = %orig;
    return show && !DKMessageNaviRemoved(DKMessageNaviItemSearch);
}

%end

%hook AWEIMMessageTabPlusButtonComponent

- (BOOL)canShowInNaviBar {
    BOOL show = %orig;
    return show && !DKMessageNaviRemoved(DKMessageNaviItemPlus);
}

%end
