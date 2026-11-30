// DKVideoDetailTable.xm — 详情页在建行和分页计算前准备视频表，让原生行位置与 Cell 使用相同高度。

#import "DouyinHeaders.h"
#import "DKVideoFeedTable.h"
#import "DKVideoFullscreen.h"
#import <math.h>
#import <objc/runtime.h>

static BOOL gDKDetailHooksInstalled;
static BOOL gDKDetailListHookInstalled;
static const CGFloat kDKDetailHeightTolerance = 0.5;
static NSUInteger gDKDetailPrepareRuns;
static NSUInteger gDKDetailPrepareChanges;
struct DKDetailHeightStats {
    NSUInteger runs;
    NSUInteger changes;
};
static DKDetailHeightStats gDKDetailFixedStats = {};
static DKDetailHeightStats gDKDetailIndexStats = {};
static DKDetailHeightStats gDKDetailRowStats = {};
static DKDetailHeightStats gDKDetailListStats = {};

@interface DKDetailTableReference : NSObject
@property (nonatomic, weak) UITableView *table;
@end

@implementation DKDetailTableReference
@end

static Class gDKLiveCardDataLayerClass;
static char kDKLiveCardTableKey;

static void DKBindLiveCardTable(AWEAwemeDetailTableViewController *controller, UITableView *table) {
    if (!gDKLiveCardDataLayerClass || !table || !NSThread.isMainThread
        || ![controller respondsToSelector:@selector(liveCardLayoutController)]) return;
    AWELivePostWorkLiveCardLayoutController *layout = [controller liveCardLayoutController];
    if (![layout respondsToSelector:@selector(dataLayer)]) return;
    id dataLayer = [layout dataLayer];
    if (![dataLayer isKindOfClass:gDKLiveCardDataLayerClass]) return;
    DKDetailTableReference *reference = objc_getAssociatedObject(dataLayer, &kDKLiveCardTableKey);
    if (!reference) {
        reference = [DKDetailTableReference new];
        objc_setAssociatedObject(dataLayer, &kDKLiveCardTableKey, reference, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    reference.table = table;
}

static void DKPrepareDetailTable(AWEAwemeDetailTableViewController *controller,
                                 UITableView *table) {
    if (!DKVideoFullscreenOn()) return;
    DKBindLiveCardTable(controller, table);
    gDKDetailPrepareRuns++;
    if (DKVideoFeedTablePrepareForController(controller, table)) {
        gDKDetailPrepareChanges++;
    }
}

// 仅统一已接管表中的整页行高；原生特殊行、自动尺寸和未就绪尺寸继续使用原返回值。
static double DKDetailFullPageHeight(UITableView *table, double nativeHeight, BOOL alignTarget) {
    NSNumber *original = DKVideoFeedTableOriginalHeight(table);
    CGFloat target = CGRectGetHeight(table.bounds);
    if (!original || !isfinite(nativeHeight) || !isfinite(target)
        || nativeHeight <= 0.0 || target <= original.doubleValue + kDKDetailHeightTolerance) {
        return nativeHeight;
    }
    if (fabs(nativeHeight - original.doubleValue) > kDKDetailHeightTolerance
        && (!alignTarget || fabs(nativeHeight - target) > kDKDetailHeightTolerance)) {
        return nativeHeight;
    }
    return target;
}

static double DKDetailRowHeight(UITableView *table, double nativeHeight,
                                DKDetailHeightStats *stats) {
    if (!DKVideoFullscreenOn() || !NSThread.isMainThread) return nativeHeight;
    stats->runs++;
    double height = DKDetailFullPageHeight(table, nativeHeight, YES);
    if (fabs(nativeHeight - height) > kDKDetailHeightTolerance) stats->changes++;
    return height;
}

NSString *DKVideoDetailTableStats(void) {
    return [NSString stringWithFormat:
        @"详情行高 Hook=%@  详情建行前准备 跑=%lu 补正=%lu  固定行高 跑=%lu 修正=%lu  "
         "索引行高 跑=%lu 修正=%lu  表代理行高 跑=%lu 修正=%lu  "
         "列表容器行高 Hook=%@ 跑=%lu 修正=%lu",
        gDKDetailHooksInstalled ? @"已安装" : @"入口缺失",
        (unsigned long)gDKDetailPrepareRuns, (unsigned long)gDKDetailPrepareChanges,
        (unsigned long)gDKDetailFixedStats.runs, (unsigned long)gDKDetailFixedStats.changes,
        (unsigned long)gDKDetailIndexStats.runs, (unsigned long)gDKDetailIndexStats.changes,
        (unsigned long)gDKDetailRowStats.runs, (unsigned long)gDKDetailRowStats.changes,
        gDKDetailListHookInstalled ? @"已安装" : @"入口缺失",
        (unsigned long)gDKDetailListStats.runs, (unsigned long)gDKDetailListStats.changes];
}

%group DKVideoDetailTableHooks

%hook AWEAwemeDetailTableViewController

- (void)setupDetailTableView {
    %orig;
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
}

- (void)viewWillLayoutSubviews {
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
    %orig;
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
}

- (double)fixedCellHeight {
    if (!DKVideoFullscreenOn()) return %orig;
    UITableView *table = self.tableView;
    DKPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DKDetailRowHeight(table, nativeHeight, &gDKDetailFixedStats);
}

- (double)cellHeightAtIndex:(long long)index {
    if (!DKVideoFullscreenOn()) return %orig;
    UITableView *table = self.tableView;
    DKPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DKDetailRowHeight(table, nativeHeight, &gDKDetailIndexStats);
}

- (double)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DKVideoFullscreenOn()) return %orig;
    DKPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DKDetailRowHeight(table, nativeHeight, &gDKDetailRowStats);
}

- (double)contentOffsetYForCellAtIndex:(long long)index {
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
    return %orig;
}

- (void)adjustTableViewHeightForTargetIndex:(long long)index {
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
    %orig;
    if (DKVideoFullscreenOn()) DKPrepareDetailTable(self, self.tableView);
}

%end

%end

// 列表容器作为详情表数据源时由它提供行高，首轮建行时表仍是原高；先准备表再统一整页行高。
%group DKDetailListContainerHooks

%hook AWEDetailFeedListContainer

- (double)heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DKVideoFullscreenOn()) return %orig;
    UITableView *table = self.tableView;
    DKPrepareDetailTable(self.pageInfo.tmp_containerVC, table);
    double nativeHeight = %orig;
    return DKDetailRowHeight(table, nativeHeight, &gDKDetailListStats);
}

%end

%end

%group DKLiveCardNormalHeightHook

%hook AWELivePostWorkLiveCardLayoutDataLayer

- (double)normalHeight {
    double height = %orig;
    if (!DKVideoFullscreenOn() || !NSThread.isMainThread) return height;
    DKDetailTableReference *reference = objc_getAssociatedObject(self, &kDKLiveCardTableKey);
    return DKDetailFullPageHeight(reference.table, height, NO);
}

%end

%end

%ctor {
    Class dataLayerClass = NSClassFromString(@"AWELivePostWorkLiveCardLayoutDataLayer");
    if (class_getInstanceMethod(dataLayerClass, @selector(normalHeight))) {
        gDKLiveCardDataLayerClass = dataLayerClass;
        %init(DKLiveCardNormalHeightHook);
    }

    Class listClass = NSClassFromString(@"AWEDetailFeedListContainer");
    if (class_getInstanceMethod(listClass, @selector(heightForRowAtIndexPath:))
        && class_getInstanceMethod(listClass, @selector(tableView))
        && class_getInstanceMethod(listClass, @selector(pageInfo))
        && class_getInstanceMethod(NSClassFromString(@"AWEDetailFeedPageInfoData"),
                                   @selector(tmp_containerVC))) {
        %init(DKDetailListContainerHooks);
        gDKDetailListHookInstalled = YES;
    }

    Class controllerClass = NSClassFromString(@"AWEAwemeDetailTableViewController");
    SEL selectors[] = {
        @selector(setupDetailTableView), @selector(viewWillLayoutSubviews),
        @selector(fixedCellHeight), @selector(cellHeightAtIndex:),
        @selector(tableView:heightForRowAtIndexPath:),
        @selector(contentOffsetYForCellAtIndex:),
        @selector(adjustTableViewHeightForTargetIndex:)
    };
    for (SEL selector : selectors) {
        if (!class_getInstanceMethod(controllerClass, selector)) return;
    }
    %init(DKVideoDetailTableHooks);
    gDKDetailHooksInstalled = YES;
}
