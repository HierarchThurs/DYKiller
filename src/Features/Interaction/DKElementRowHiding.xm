// DKElementRowHiding.xm — 在 -setHidden: 汇聚点写入「宿主请求值 || 应移除」，关联对象记录宿主值用于复位。

#import "DKElementRowHiding.h"
#import "DouyinHeaders.h"
#import "DKInteractionAppearance.h"
#import "DKPlaybackClean.h"
#import <objc/runtime.h>

static char kDKRowHostHiddenKey;
static char kDKRowRemovedKey;

BOOL DKElementRowHostHidden(UIView *row) {
    NSNumber *host = objc_getAssociatedObject(row, &kDKRowHostHiddenKey);
    return host ? host.boolValue : row.hidden;
}

BOOL DKElementRowShouldRemove(UIView *row) {
    return DKPlaybackCleanRowRemoved(row) || DKInteractionRowRemoved(row);
}

void DKElementRowSync(UIView *row) {
    if (!row) return;
    BOOL removed = objc_getAssociatedObject(row, &kDKRowRemovedKey) != nil;
    BOOL remove = DKElementRowShouldRemove(row);
    if (!removed && !remove) return;

    BOOL hostHidden = DKElementRowHostHidden(row);
    if (removed != remove || row.hidden != (hostHidden || remove)) [row setHidden:hostHidden];
}

%hook AWEBaseElementView

- (void)setHidden:(BOOL)hidden {
    BOOL remove = DKElementRowShouldRemove(self);
    objc_setAssociatedObject(self, &kDKRowHostHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &kDKRowRemovedKey, remove ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(hidden || remove);
}

%end

%ctor {
    %init;
}
