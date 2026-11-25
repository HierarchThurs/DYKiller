// DKVideoFeedTable.xm — 视频表撑高与 HUD 钉位，首页和详情页共用几何判据。

#import "DKVideoFeedTable.h"
#import "DKVideoFullscreen.h"
#import "DouyinHeaders.h"
#import <objc/runtime.h>
#import <math.h>

static const CGFloat kDKFeedTolerance = 0.5;
// 表高需达到容器高度一半以上，排除布局早期半成品尺寸。
static const CGFloat kDKFeedMinHeightRatio = 0.5;
static const NSUInteger kDKFeedAncestorLimit = 8;

// 撑高前的表高，供还原与 HUD 钉位共用。
static char kDKFeedOriginalHeightKey;
static char kDKPadFeedBottomReserveKey;
static NSHashTable<UITableView *> *gStretchedTables = nil;

#pragma mark - 命中统计

static NSUInteger gHitSetFrame = 0;
static NSUInteger gHitFallback = 0;
static NSUInteger gHitTableSetFrame = 0;
static NSUInteger gHitTableLayout = 0;
struct DKFeedTableLayoutStats {
    NSUInteger runs;
    NSUInteger adjustments;
};
static DKFeedTableLayoutStats gFeedTableLayoutStats = {};
static DKFeedTableLayoutStats gDetailTableLayoutStats = {};
static DKFeedTableLayoutStats gFeedTableLayoutPreStats = {};
static DKFeedTableLayoutStats gDetailTableLayoutPreStats = {};

NSString *DKVideoFeedTableStats(void) {
    return [NSString stringWithFormat:
            @"HUD setFrame=%lu  HUD 布局后兜底=%lu  表 setFrame补正=%lu  表控制器布局补正=%lu  "
             "首页控制器布局 跑=%lu 补正=%lu  详情控制器布局 跑=%lu 补正=%lu  "
             "首页原生布局前 跑=%lu 补正=%lu  详情原生布局前 跑=%lu 补正=%lu  %@",
            (unsigned long)gHitSetFrame,
            (unsigned long)gHitFallback,
            (unsigned long)gHitTableSetFrame,
            (unsigned long)gHitTableLayout,
            (unsigned long)gFeedTableLayoutStats.runs,
            (unsigned long)gFeedTableLayoutStats.adjustments,
            (unsigned long)gDetailTableLayoutStats.runs,
            (unsigned long)gDetailTableLayoutStats.adjustments,
            (unsigned long)gFeedTableLayoutPreStats.runs,
            (unsigned long)gFeedTableLayoutPreStats.adjustments,
            (unsigned long)gDetailTableLayoutPreStats.runs,
            (unsigned long)gDetailTableLayoutPreStats.adjustments,
            DKVideoPadFeedTableStats()];
}

#pragma mark - 目标判定

Class DKVideoFeedTableClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEFeedDataSafeTableView"); });
    return cls;
}

UIView *DKFeedTableForView(UIView *view) {
    Class tableCls = DKVideoFeedTableClass();
    if (!tableCls) return nil;

    UIView *ancestor = view.superview;
    for (NSUInteger i = 0; ancestor && i < kDKFeedAncestorLimit; i++, ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:tableCls]) return ancestor;
    }
    return nil;
}

NSNumber *DKVideoFeedTableOriginalHeight(UIView *table) {
    NSNumber *original = objc_getAssociatedObject(table, &kDKFeedOriginalHeightKey);
    if (original && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        NSNumber *reserve = objc_getAssociatedObject(table, &kDKPadFeedBottomReserveKey);
        CGFloat full = CGRectGetHeight(table.superview ? table.superview.bounds : table.bounds);
        CGFloat native = full - reserve.doubleValue;
        if (reserve && isfinite(native) && native > 0.0) return @(native);
    }
    return original;
}

static CGFloat DKFeedOriginalHeight(UIView *view) {
    if (!DKVideoFullscreenOn()) return 0.0;
    return DKVideoFeedTableOriginalHeight(DKFeedTableForView(view)).doubleValue;
}

#pragma mark - 撑高视频表

// 共享撑高规则，已达目标高度直接放行。
static CGRect DKFeedTableAdjustFrameToHeight(UITableView *table, CGRect frame, CGFloat target) {
    if (!DKVideoFullscreenOn()) {
        // 关闭后清标记放行，避免 HUD 继续被钉。
        objc_setAssociatedObject(table, &kDKFeedOriginalHeightKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(table, &kDKPadFeedBottomReserveKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return CGRectNull;
    }

    CGFloat current = CGRectGetHeight(frame);
    // 排除未被底栏压缩的表及布局早期半成品尺寸。
    if (!isfinite(target) || !isfinite(current)
        || target <= 0.0
        || current >= target - kDKFeedTolerance
        || current < target * kDKFeedMinHeightRatio) {
        return CGRectNull;
    }

    if (!objc_getAssociatedObject(table, &kDKFeedOriginalHeightKey)) {
        objc_setAssociatedObject(table, &kDKFeedOriginalHeightKey, @(current),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gStretchedTables addObject:table];
        // iPad 记录底部预留量，旋转时按当前容器高度重算原生高度。
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            objc_setAssociatedObject(table, &kDKPadFeedBottomReserveKey, @(target - current),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    frame.size.height = target;
    return frame;
}

CGRect DKVideoFeedTableAdjustFrame(UITableView *table, CGRect frame) {
    return DKFeedTableAdjustFrameToHeight(table, frame,
        CGRectGetHeight(table.superview.bounds));
}

// 详情表建行前可能尚未入树，回退取控制器根视图高度并记录原高。
BOOL DKVideoFeedTablePrepareForController(UIViewController *controller, UITableView *table) {
    if (!DKVideoFullscreenOn() || !NSThread.isMainThread || !table) return NO;
    Class tableClass = DKVideoFeedTableClass();
    UIView *root = controller.viewIfLoaded;
    if (!tableClass || ![table isKindOfClass:tableClass] || !root) return NO;
    UIWindow *window = table.window ?: root.window;
    if (window && window.windowLevel != UIWindowLevelNormal) return NO;
    if (table.superview && ![table isDescendantOfView:root]) return NO;
    if (!CGAffineTransformIsIdentity(table.transform)) return NO;

    CGFloat target = table.superview
        ? CGRectGetHeight(table.superview.bounds) : CGRectGetHeight(root.bounds);
    CGRect adjusted = DKFeedTableAdjustFrameToHeight(table, table.frame, target);
    if (CGRectIsNull(adjusted)) return NO;
    table.frame = adjusted;
    return YES;
}

// 写入阶段即刻维持满高，避免宿主重置表高（如关闭评论区）后出现布局空窗。
%hook AWEFeedDataSafeTableView

- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DKVideoFeedTableAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    gHitTableSetFrame++;
    %orig(adjusted);
}

%end

%hook AWEFeedTableView

- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DKVideoFeedTableAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    gHitTableSetFrame++;
    %orig(adjusted);
}

%end

// 原生布局前后各同步一次表高，使行高与滚动锚点按满高计算。
static void DKSyncFeedTableLayout(UITableView *table, DKFeedTableLayoutStats *stats) {
    stats->runs++;
    if (!table) return;

    CGRect adjusted = DKVideoFeedTableAdjustFrame(table, table.frame);
    if (CGRectIsNull(adjusted)) return;

    table.frame = adjusted;
    gHitTableLayout++;
    stats->adjustments++;
}

%hook AWEFeedTableViewController

- (void)viewDidLayoutSubviews {
    if (DKVideoFullscreenOn()) DKSyncFeedTableLayout(self.tableView, &gFeedTableLayoutPreStats);
    %orig;
    if (!DKVideoFullscreenOn()) return;
    DKSyncFeedTableLayout(self.tableView, &gFeedTableLayoutStats);
}

%end

%hook AWEAwemeDetailTableViewController

- (void)viewDidLayoutSubviews {
    if (DKVideoFullscreenOn()) DKSyncFeedTableLayout(self.tableView, &gDetailTableLayoutPreStats);
    %orig;
    if (!DKVideoFullscreenOn()) return;
    DKSyncFeedTableLayout(self.tableView, &gDetailTableLayoutStats);
}

%end

#pragma mark - HUD 钉位

// iPad 旋转会通过 autoresizing 同时增减 HUD 高度；评论原生缩小态继续由宿主管理。
static BOOL DKFeedHUDPinsBothDirections(UIView *view) {
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) return NO;
    if (DKCommentFreezeOn()) return YES;
    id owner = view.nextResponder;
    return [owner respondsToSelector:@selector(isCommentVCShowing)] && ![owner isCommentVCShowing];
}

// 由 DKVideoGeometry.xm 总入口分派（HUD 根视图为裸 UIView）；仅钉位已撑高视频表内的 HUD，其余放行。
CGRect DKFeedHUDAdjustFrame(UIView *view, CGRect frame) {
    if (!DKVideoFullscreenOn()) return CGRectNull;

    UIView *table = DKFeedTableForView(view);
    if (!table) return CGRectNull;

    NSNumber *original = DKVideoFeedTableOriginalHeight(table);
    if (!original) return CGRectNull;

    // iPad 双向对齐基线以适配旋转，其余保留原生缩小态。
    CGFloat pinned = original.doubleValue;
    if (DKFeedHUDPinsBothDirections(view)) {
        if (fabs(CGRectGetMinY(frame)) <= kDKFeedTolerance
            && fabs(CGRectGetHeight(frame) - pinned) <= kDKFeedTolerance) return CGRectNull;
        frame.origin.y = 0.0;
    } else if (CGRectGetHeight(frame) <= pinned + kDKFeedTolerance) return CGRectNull;

    gHitSetFrame++;
    frame.size.height = pinned;
    return frame;
}

// HUD 入树后按表原高同步尺寸。
%hook AWEPlayInteractionViewController

- (void)viewDidLayoutSubviews {
    %orig;

    UIView *view = self.viewIfLoaded;
    if (!view) return;

    CGFloat original = DKFeedOriginalHeight(view);
    if (original <= 0.0) return;

    CGRect frame = view.frame;
    BOOL heightFits = DKFeedHUDPinsBothDirections(view)
        ? fabs(CGRectGetHeight(frame) - original) <= kDKFeedTolerance
        : CGRectGetHeight(frame) <= original + kDKFeedTolerance;
    if (fabs(CGRectGetMinY(frame)) <= kDKFeedTolerance
        && heightFits) {
        return;
    }

    view.frame = CGRectMake(CGRectGetMinX(frame), 0.0, CGRectGetWidth(frame), original);
    gHitFallback++;
}

%end

#pragma mark - 还原

static void DKVideoFeedTableRestore(void) {
    for (UITableView *table in gStretchedTables.allObjects) {
        NSNumber *original = DKVideoFeedTableOriginalHeight(table);
        if (!original) continue;

        objc_setAssociatedObject(table, &kDKFeedOriginalHeightKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(table, &kDKPadFeedBottomReserveKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGRect frame = table.frame;
        frame.size.height = original.doubleValue;
        table.frame = frame;
    }
    [gStretchedTables removeAllObjects];
}

%ctor {
    gStretchedTables = [NSHashTable weakObjectsHashTable];
    DKVideoFullscreenRegisterRestore(DKVideoFeedTableRestore);
}
