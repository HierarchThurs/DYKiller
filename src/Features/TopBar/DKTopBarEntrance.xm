// DKTopBarEntrance.xm — 顶栏入口（左侧栏 ≡ 与搜索图标）的隐藏/移除，并同步评论区搜索图标副本。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKTopBarAlpha.h"
#import "DKTopBarGlass.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/runtime.h>

typedef NS_ENUM(NSInteger, DKTopBarEntranceKind) {
    DKTopBarEntranceNone = 0,
    DKTopBarEntranceSideBar,
    DKTopBarEntranceSearch,
};

typedef NS_ENUM(NSInteger, DKTopBarEntranceMode) {
    DKTopBarEntranceShown = 0,
    DKTopBarEntranceHidden,
    DKTopBarEntranceRemoved,
};

static char kDKEntranceKindKey;
static char kDKEntranceInteractionKey;

// 隐藏用全透明 mask（不改 hidden/alpha，保留点击命中）；移除才额外在 hitTest 或副本交互上禁用点击。
// 槽位子树只有两三层，按类名找入口视图。
static DKTopBarEntranceKind DKEntranceKindInView(UIView *view, NSInteger depth) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:%c(AWELeftSideBarEntranceView)]) return DKTopBarEntranceSideBar;
        if ([sub isKindOfClass:%c(AWEHPDiscoverFeedEntranceView)]) return DKTopBarEntranceSearch;
        if (depth > 1) {
            DKTopBarEntranceKind kind = DKEntranceKindInView(sub, depth - 1);
            if (kind != DKTopBarEntranceNone) return kind;
        }
    }
    return DKTopBarEntranceNone;
}

static DKTopBarEntranceMode DKEntranceMode(DKTopBarEntranceKind kind) {
    NSString *key = kind == DKTopBarEntranceSideBar ? DKKeyTopBarSideBarMode
                  : kind == DKTopBarEntranceSearch ? DKKeyTopBarSearchMode : nil;
    if (!key) return DKTopBarEntranceShown;
    NSInteger mode = DKPrefInteger(key);
    if (mode == DKTopBarEntranceHidden) return DKTopBarEntranceHidden;
    if (mode == DKTopBarEntranceRemoved) return DKTopBarEntranceRemoved;
    return DKTopBarEntranceShown;
}

// 槽位类型记在关联对象上，hitTest 直接读，不在每次触摸时遍历子树。
static DKTopBarEntranceKind DKEntranceRefreshKind(UIView *item) {
    DKTopBarEntranceKind kind = DKEntranceKindInView(item, 3);
    objc_setAssociatedObject(item, &kDKEntranceKindKey, kind ? @(kind) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return kind;
}

static DKTopBarEntranceKind DKEntranceCachedKind(UIView *item) {
    return (DKTopBarEntranceKind)[objc_getAssociatedObject(item, &kDKEntranceKindKey) integerValue];
}

static void DKEntranceApply(UIView *item) {
    DKTopBarEntranceMode mode = DKEntranceMode(DKEntranceRefreshKind(item));
    DKAdjustFade(item, mode == DKTopBarEntranceShown ? 1.0 : 0.0, item.bounds.size);
}

// 移除时关掉副本交互；恢复时只还原自己关掉的。
static void DKEntranceApplySearchCopy(UIView *copy) {
    if (![copy isKindOfClass:UIView.class]) return;
    DKTopBarEntranceMode mode = DKEntranceMode(DKTopBarEntranceSearch);
    DKAdjustFade(copy, mode == DKTopBarEntranceShown ? DKTopBarAlphaFactor() : 0.0, copy.bounds.size);
    DKTopBarGlassApplySearchCopy(copy, mode == DKTopBarEntranceShown);

    BOOL disabledByUs = [objc_getAssociatedObject(copy, &kDKEntranceInteractionKey) boolValue];
    if (mode == DKTopBarEntranceRemoved) {
        if (!copy.userInteractionEnabled) return;
        copy.userInteractionEnabled = NO;
        objc_setAssociatedObject(copy, &kDKEntranceInteractionKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (disabledByUs) {
        copy.userInteractionEnabled = YES;
        objc_setAssociatedObject(copy, &kDKEntranceInteractionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%hook AWEHPTopBarCTAItemView

- (void)layoutSubviews {
    %orig;
    DKEntranceApply(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKEntranceApply(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (DKEntranceMode(DKEntranceCachedKind(self)) == DKTopBarEntranceRemoved) return nil;
    if (DKTopBarGlassSlotRejectsPoint(self, point)) return nil;
    return %orig;
}

%end

// 评论区每次打开都会重新配置副本，设置改动在下次打开评论区时生效。
%hook AWEHPTopBarSearchEntranceController

- (void)setupCopyFeedDiscoverEntranceView:(UIView *)view {
    %orig;
    DKEntranceApplySearchCopy(view);
}

%end
