// DKCommentHeaderClean.xm — 评论区顶部业务标签行与评论分页的显示/隐藏/移除。
#import "DKCommentHeaderClean.h"
#import "DKCommentHeaderCatalog.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/message.h>
#import <objc/runtime.h>

typedef void (^DKHeaderTopCallback)(BOOL, BOOL);
typedef void (^DKHeaderHeightCallback)(double);

@interface DKCommentHeaderSection : NSObject
@property (nonatomic, copy) void (^didUpdateHeight)(double);
@property (nonatomic, copy) void (^didTopBarUpdate)(BOOL, BOOL);
- (double)currentHeight;
- (void)updateLayout:(BOOL)animated completion:(id)completion;
@end

@interface DKCommentHeaderCell : UICollectionViewCell
@end

@interface DKCommentHeaderInner : UIViewController
- (double)heightForSegmentedControl;
@end

@interface DKHeaderSearchView : UIView
@end
@interface DKHeaderLunaView : UIView
@end
@interface DKHeaderPOIView : UIView
@end
@interface DKHeaderTemplateView : UIView
@end
@interface DKHeaderSeriesView : UIView
@end
@interface DKHeaderCountLabel : UIView
@end
@interface DKHeaderComponentContainer : NSObject
- (UIView *)mountedView;
@end

@interface AWETabContainerSectionViewModel : NSObject
@end

@interface IESSegmentedControl : UIView
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic) NSInteger selectedIndex;
@end

#pragma mark - 判据表

static NSString *const kDKHeaderTemplateClass = @"AWECommentPanelHeaderSwiftImpl.CommentHeaderTemplateAnchorView";
static NSString *const kDKHeaderCountLabelClass = @"AWECommentSwiftBizUI.CommentInteractionBaseLabel";

// 仅通过已公开给 ObjC 的无参对象 getter 取值，不解释 Swift 存储。
static id DKHeaderObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL DKHeaderIsKind(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}

#pragma mark - 状态

@interface DKCommentHeaderState : NSObject
@property (nonatomic, weak) DKCommentHeaderSection *section;
@property (nonatomic, weak) UICollectionViewCell *cell;
@property (nonatomic, weak) id model;
@property (nonatomic, weak) UIView *leaf;
@property (nonatomic, weak) UIView *countLabel;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL recorded;
@property (nonatomic) DKDisplayMode mode;
@property (nonatomic) double retainedHeight;
@property (nonatomic, weak) id tabSection;
@property (nonatomic, copy) void (^nativeHeight)(double);
@property (nonatomic, copy) void (^nativeTop)(BOOL, BOOL);
@property (nonatomic) double height;
@property (nonatomic) BOOL onlyCount;
@property (nonatomic) BOOL hasBiz;
@property (nonatomic) BOOL hasTopState;
@property (nonatomic) BOOL collapsed;
@property (nonatomic) BOOL scheduled;
@property (nonatomic) BOOL syncScheduled;
@property (nonatomic, strong) NSHashTable<UIView *> *regions;
@end
@implementation DKCommentHeaderState
@end

static char kDKHeaderStateKey;
static char kDKHeaderHiddenTabsKey;
static char kDKHeaderHostHiddenKey;
static char kDKHeaderRemovedKey;
static char kDKHeaderCountPinKey;

// 以下状态只在主线程读写。
static BOOL gDKHeaderInternalWrite;
static NSUInteger gDKHeaderPinnedLabels;
static NSUInteger gDKHeaderHiddenBlocked;
static NSUInteger gDKHeaderFramePinned;
static NSUInteger gDKHeaderTabFilters;
static NSString *gDKHeaderHooks;
static __weak DKCommentHeaderState *gDKHeaderLastState;

static DKCommentHeaderState *DKHeaderState(DKCommentHeaderSection *section) {
    DKCommentHeaderState *state = objc_getAssociatedObject(section, &kDKHeaderStateKey);
    if (!state) {
        state = [DKCommentHeaderState new];
        state.section = section;
        objc_setAssociatedObject(section, &kDKHeaderStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id owner = DKHeaderObject(section, @"viewController");
    if (DKHeaderIsKind(owner, @"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController")) {
        DKCommentHeaderState *previous = objc_getAssociatedObject(owner, &kDKHeaderStateKey);
        if (previous != state) {
            state.tabSection = previous.tabSection;
            objc_setAssociatedObject(owner, &kDKHeaderStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return state;
}

#pragma mark - 业务视图显隐

static void DKHeaderSync(DKCommentHeaderState *state);

// 合并到下一轮主队列同步，覆盖组件晚到挂载、其后没有 configCell 或 cell 布局回调的情况。
static void DKHeaderScheduleSync(DKCommentHeaderState *state) {
    if (state.syncScheduled) return;
    state.syncScheduled = YES;
    __weak DKCommentHeaderState *weakState = state;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKCommentHeaderState *current = weakState;
        current.syncScheduled = NO;
        if (current.cell) DKHeaderSync(current);
    });
}

// 宿主写入的业务视图尚不是所属顶部的当前业务行时，安排一次同步。
static void DKHeaderNoteMount(UIView *view) {
    NSUInteger depth = 0;
    for (UIView *ancestor = view.superview; ancestor && depth < 6; ancestor = ancestor.superview, depth++) {
        DKCommentHeaderState *state = objc_getAssociatedObject(ancestor, &kDKHeaderStateKey);
        if (![state isKindOfClass:DKCommentHeaderState.class]) continue;
        if (state.cell == ancestor && (DKPrefBool(DKKeyCommentRemoveAllTopTags) || state.leaf != view)) DKHeaderScheduleSync(state);
        return;
    }
}

// 业务视图由组件 mount 反复写 hidden；守门记录宿主请求值，本模块移除期间保持隐藏。
static BOOL DKHeaderGuardHidden(UIView *view, BOOL hidden) {
    if (gDKHeaderInternalWrite) return hidden;
    objc_setAssociatedObject(view, &kDKHeaderHostHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!objc_getAssociatedObject(view, &kDKHeaderRemovedKey)) {
        DKHeaderNoteMount(view);
        return hidden;
    }
    if (!hidden) gDKHeaderHiddenBlocked++;
    return YES;
}

static BOOL DKHeaderHostHidden(UIView *view) {
    NSNumber *host = objc_getAssociatedObject(view, &kDKHeaderHostHiddenKey);
    return host ? host.boolValue : view.hidden;
}

static void DKHeaderWriteHidden(UIView *view, BOOL hidden) {
    if (view.hidden == hidden) return;
    gDKHeaderInternalWrite = YES;
    view.hidden = hidden;
    gDKHeaderInternalWrite = NO;
}

// 当前作品的通用标签模型：section.viewController 向上找到评论容器，取 model.commonAnchor.basicInfoModel。
static id DKHeaderAnchorInfo(DKCommentHeaderSection *section) {
    id owner = DKHeaderObject(section, @"viewController");
    if (![owner isKindOfClass:UIViewController.class]) return nil;
    for (UIViewController *vc = owner; vc; vc = vc.parentViewController) {
        if (!DKHeaderIsKind(vc, @"AWECommentContainerViewController")) continue;
        return DKHeaderObject(DKHeaderObject(DKHeaderObject(vc, @"model"), @"commonAnchor"), @"basicInfoModel");
    }
    return nil;
}

static NSString *DKHeaderText(id text) {
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : nil;
}

// 业务视图都来自 UIKit 之外的镜像；UIKit 自身的视图只作容器，继续向下找业务分支。
static BOOL DKHeaderIsContainer(UIView *view) {
    static NSBundle *uikit;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ uikit = [NSBundle bundleForClass:UIView.class]; });
    return [NSBundle bundleForClass:view.class] == uikit;
}

// 业务分支的身份：通用模板为作品标签的业务名，其余为宿主视图类名；计数 label 与取不到业务名的模板没有身份。
static NSString *DKHeaderIdentity(UIView *view, DKCommentHeaderSection *section) {
    if (DKHeaderIsKind(view, kDKHeaderCountLabelClass)) return nil;
    if (DKHeaderIsKind(view, kDKHeaderTemplateClass)) return DKHeaderText(DKHeaderObject(DKHeaderAnchorInfo(section), @"name"));
    return NSStringFromClass(view.class);
}

// 分支内深度优先的第一段可见文字。
static NSString *DKHeaderFirstText(UIView *view, NSUInteger depth) {
    if (view.hidden || view.alpha <= 0.01) return nil;
    if ([view isKindOfClass:UILabel.class]) return DKHeaderText(((UILabel *)view).text);
    if (!depth) return nil;
    for (UIView *child in view.subviews) {
        NSString *text = DKHeaderFirstText(child, depth - 1);
        if (text) return text;
    }
    return nil;
}

// 首次原文：通用模板取作品标签的标题与描述，其余取分支内第一段可见文字，没有文字时为类名末段。
static NSString *DKHeaderRawTitle(UIView *leaf, DKCommentHeaderSection *section, NSString *identifier, DKCatalog *catalog) {
    if (DKHeaderIsKind(leaf, kDKHeaderTemplateClass)) {
        id info = DKHeaderAnchorInfo(section);
        return [catalog rawTitleWithTitle:DKHeaderText(DKHeaderObject(DKHeaderObject(info, @"titleModel"), @"content"))
                                   detail:DKHeaderText(DKHeaderObject(DKHeaderObject(info, @"descModel"), @"content"))
                               identifier:identifier];
    }
    NSString *text = DKHeaderFirstText(leaf, 4) ?: [identifier componentsSeparatedByString:@"."].lastObject;
    return [catalog rawTitleWithTitle:text detail:nil identifier:identifier];
}

// 接受独占业务分支，以及原生单计数标题与一个业务分支并列的结构。
static UIView *DKHeaderLeaf(DKCommentHeaderState *state, NSString **identifier, UIView **countLabel) {
    UIView *content = state.cell.contentView;
    UIView *root = content;
    for (NSUInteger depth = 0; root && depth < 6; depth++) {
        if (DKHeaderHostHidden(root)) return nil;
        if (root != content && !DKHeaderIsContainer(root)) {
            NSString *candidate = DKHeaderIdentity(root, state.section);
            if (!candidate) return nil;
            *identifier = candidate;
            return root;
        }
        UIView *branch = nil;
        for (UIView *child in root.subviews) {
            if (DKHeaderIsKind(child, kDKHeaderCountLabelClass) && !child.hidden) {
                if (*countLabel) return nil;
                *countLabel = child;
            } else {
                if (branch) return nil;
                branch = child;
            }
        }
        root = branch;
    }
    return nil;
}

static void DKHeaderApplyLeaf(UIView *leaf, DKDisplayMode mode) {
    if (!leaf) return;
    // 隐藏与移除都挂透明 mask：未守门的业务类被宿主重写 hidden 时仍保持不可见。
    DKAdjustFade(leaf, mode == DKDisplayModeShow ? 1.0 : 0.0, CGSizeZero);
    NSArray<NSNumber *> *original = objc_getAssociatedObject(leaf, &kDKHeaderRemovedKey);
    BOOL remove = mode == DKDisplayModeRemove;
    BOOL host = DKHeaderHostHidden(leaf);
    if (remove && !original) {
        objc_setAssociatedObject(leaf, &kDKHeaderHostHiddenKey, @(host), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(leaf, &kDKHeaderRemovedKey,
            @[ @(leaf.userInteractionEnabled), @(leaf.accessibilityElementsHidden) ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        leaf.userInteractionEnabled = NO;
        leaf.accessibilityElementsHidden = YES;
    } else if (!remove && original) {
        objc_setAssociatedObject(leaf, &kDKHeaderRemovedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        leaf.userInteractionEnabled = original[0].boolValue;
        leaf.accessibilityElementsHidden = original[1].boolValue;
    }
    if (remove || original) DKHeaderWriteHidden(leaf, host || remove);
}

static UIView *DKHeaderRegionCount(UIView *root) {
    // 原生计数是业务容器的直接子视图；业务分支内部的同类文字仍随业务移除。
    for (UIView *child in root.subviews) {
        if (DKHeaderIsKind(child, kDKHeaderCountLabelClass) && !DKHeaderHostHidden(child)) return child;
    }
    return nil;
}

// 在顶部业务容器中仅保留原生计数，其余完整分支均由总开关接管。
static void DKHeaderCollectRegions(UIView *root, UIView *count, NSHashTable<UIView *> *regions) {
    if (root == count) return;
    if (!count) { [regions addObject:root]; return; }
    for (UIView *child in root.subviews) if (child != count) [regions addObject:child];
}

static void DKHeaderRemoveRegions(DKCommentHeaderState *state, NSHashTable<UIView *> *regions) {
    for (UIView *view in state.regions) {
        if (![regions containsObject:view]) DKHeaderApplyLeaf(view, DKDisplayModeShow);
    }
    for (UIView *view in regions) DKHeaderApplyLeaf(view, DKDisplayModeRemove);
    state.regions = regions;
}

#pragma mark - 计数单行

// 收拢中的计数 label：记录宿主最后请求的 frame，纵向居中到 row 顶部的保留单行。
@interface DKHeaderCountPin : NSObject
@property (nonatomic) CGRect hostFrame;
@property (nonatomic, weak) UIView *row;
@property (nonatomic) CGFloat rowHeight;
@end
@implementation DKHeaderCountPin
- (instancetype)init {
    if ((self = [super init])) gDKHeaderPinnedLabels++;
    return self;
}
- (void)dealloc {
    gDKHeaderPinnedLabels--;
}
@end

static CGRect DKHeaderPinnedFrame(UIView *label, DKHeaderCountPin *pin, CGRect frame) {
    UIView *row = pin.row;
    if (!row || !label.superview) return frame;
    CGFloat mid = [row convertPoint:CGPointMake(0.0, pin.rowHeight * 0.5) toView:label.superview].y;
    frame.origin.y = mid - frame.size.height * 0.5;
    return frame;
}

// 组件 mount 用 setFrame: 定位计数 label；收拢期间把宿主请求值改写到保留单行。
static CGRect DKHeaderGuardCountFrame(UIView *label, CGRect frame) {
    if (!gDKHeaderPinnedLabels || gDKHeaderInternalWrite) return frame;
    DKHeaderCountPin *pin = objc_getAssociatedObject(label, &kDKHeaderCountPinKey);
    if (!pin) return frame;
    pin.hostFrame = frame;
    CGRect pinned = DKHeaderPinnedFrame(label, pin, frame);
    if (!CGRectEqualToRect(pinned, frame)) gDKHeaderFramePinned++;
    return pinned;
}

static void DKHeaderWriteFrame(UIView *view, CGRect frame) {
    if (CGRectEqualToRect(view.frame, frame)) return;
    gDKHeaderInternalWrite = YES;
    view.frame = frame;
    gDKHeaderInternalWrite = NO;
}

// rowHeight > 0 时居中到 row 顶部的单行；0 时还原宿主最后请求的 frame。
static void DKHeaderPinCount(UIView *label, UIView *row, CGFloat rowHeight) {
    if (!label) return;
    DKHeaderCountPin *pin = objc_getAssociatedObject(label, &kDKHeaderCountPinKey);
    if (rowHeight <= 0.0) {
        if (!pin) return;
        CGRect host = pin.hostFrame;
        objc_setAssociatedObject(label, &kDKHeaderCountPinKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKHeaderWriteFrame(label, host);
        return;
    }
    if (!pin) {
        pin = [DKHeaderCountPin new];
        pin.hostFrame = label.frame;
        objc_setAssociatedObject(label, &kDKHeaderCountPinKey, pin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pin.row = row;
    pin.rowHeight = rowHeight;
    DKHeaderWriteFrame(label, DKHeaderPinnedFrame(label, pin, pin.hostFrame));
}

// 原生标题栏提供单行几何；只读取其尺寸，不启用该隐藏视图或改动按钮。
static double DKHeaderCountRowHeight(DKCommentHeaderState *state) {
    UIViewController *owner = DKHeaderObject(state.section, @"viewController");
    if (![owner isKindOfClass:UIViewController.class] || !owner.isViewLoaded) return 0.0;
    for (UIView *view in owner.view.subviews) {
        if (DKHeaderIsKind(view, @"AWECommentPanelContainerSwiftImpl.CommentVCHeaderCloseBar")) {
            CGFloat height = view.bounds.size.height;
            if (height > 0.0 && height >= state.countLabel.bounds.size.height) return height;
        }
    }
    return 0.0;
}

#pragma mark - 同步与原生布局更新

static double DKHeaderEffectiveHeight(DKCommentHeaderState *state, double nativeHeight) {
    return state.collapsed ? state.retainedHeight : nativeHeight;
}

// 在当前配置/布局结束后走宿主的更新回调，合并同一轮重复通知。
static void DKHeaderScheduleLayout(DKCommentHeaderState *state) {
    if (state.scheduled) return;
    state.scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        state.scheduled = NO;
        if (!state.section || !state.cell) return;
        if (state.hasTopState && state.nativeTop) {
            state.nativeTop(state.collapsed ? state.countLabel != nil : state.onlyCount, state.collapsed ? NO : state.hasBiz);
        }
        id owner = DKHeaderObject(state.section, @"viewController");
        SEL selector = NSSelectorFromString(@"segmentedControlForSectionController:");
        if (state.tabSection && [owner respondsToSelector:selector]) {
            ((id (*)(id, SEL, id))objc_msgSend)(owner, selector, state.tabSection);
        }
        if (state.nativeHeight) state.nativeHeight(DKHeaderEffectiveHeight(state, state.height));
        [state.section updateLayout:NO completion:nil];
    });
}

static void DKHeaderSync(DKCommentHeaderState *state) {
    BOOL removeAll = DKPrefBool(DKKeyCommentRemoveAllTopTags);
    if (!removeAll) DKHeaderRemoveRegions(state, nil);
    NSString *identifier = nil;
    UIView *countLabel = nil;
    UIView *leaf = DKHeaderLeaf(state, &identifier, &countLabel);
    if (removeAll) countLabel = DKHeaderRegionCount(state.cell.contentView);
    else if (!leaf) countLabel = nil;
    if (state.leaf != leaf) DKHeaderApplyLeaf(state.leaf, DKDisplayModeShow);
    if (state.countLabel != countLabel) DKHeaderPinCount(state.countLabel, nil, 0.0);
    if (state.leaf != leaf || ![state.identifier isEqualToString:identifier]) state.recorded = NO;
    state.leaf = leaf;
    state.countLabel = countLabel;
    state.identifier = identifier;
    if (leaf && !state.recorded) {
        DKCommentHeaderSection *section = state.section;
        state.recorded = DKCommentHeaderRecord(DKCommentHeaderCatalogTopTags, identifier, ^NSString *(DKCatalog *catalog) {
            return DKHeaderRawTitle(leaf, section, identifier, catalog);
        });
    }
    DKDisplayMode mode = DKCommentHeaderItemMode(DKCommentHeaderCatalogTopTags, identifier);
    if (removeAll) mode = DKDisplayModeRemove;
    state.mode = mode;
    // 「移除全部」由区域接管，业务行不再单独处理。
    if (!removeAll) DKHeaderApplyLeaf(leaf, mode);
    id models = DKHeaderObject(state.section, @"modelsArray");
    BOOL singleItem = [models isKindOfClass:NSArray.class] && [models count] == 1 && [models firstObject] == state.model;
    double retainedHeight = countLabel ? DKHeaderCountRowHeight(state) : 0.0;
    BOOL collapsed = (removeAll || leaf) && mode == DKDisplayModeRemove && singleItem && (!countLabel || retainedHeight > 0.0);
    BOOL changed = state.collapsed != collapsed || (collapsed && state.retainedHeight != retainedHeight);
    state.collapsed = collapsed;
    state.retainedHeight = retainedHeight;
    DKHeaderPinCount(countLabel, state.cell.contentView, collapsed ? retainedHeight : 0.0);
    if (removeAll) {
        NSHashTable *regions = [NSHashTable weakObjectsHashTable];
        DKHeaderCollectRegions(state.cell.contentView, countLabel, regions);
        DKHeaderRemoveRegions(state, regions);
    }
    gDKHeaderLastState = state;
    if (changed) DKHeaderScheduleLayout(state);
}

#pragma mark - 评论分页

static NSUInteger DKHeaderTab(id model) {
    if (!DKHeaderIsKind(model, @"AWECommentPanelContainerSwiftImpl.CommentTabModel")) return NSNotFound;
    SEL selector = NSSelectorFromString(@"tab");
    NSMethodSignature *signature = [model methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || strcmp(signature.methodReturnType, @encode(NSUInteger)) != 0) return NSNotFound;
    return ((NSUInteger (*)(id, SEL))objc_msgSend)(model, selector);
}

static DKDisplayMode DKHeaderTabMode(NSUInteger tab) {
    return DKCommentHeaderItemMode(DKCommentHeaderCatalogTabs, DKCommentTabIdentifier(tab));
}

// 收录业务分页，首次原文为去掉计数的分页标题。
static void DKHeaderRecordTab(id model, NSUInteger tab) {
    NSString *identifier = DKCommentTabIdentifier(tab);
    if (!identifier) return;
    DKCommentHeaderRecord(DKCommentHeaderCatalogTabs, identifier, ^NSString *(DKCatalog *catalog) {
        return [catalog rawTitleWithTitle:DKCommentTabTitle(DKHeaderObject(model, @"title")) detail:nil identifier:identifier];
    });
}

// 只处理含评论 tab 的评论分页：先收录其中的业务分页，再过滤移除项，保留其余项的顺序和对象身份。
static NSArray *DKHeaderFilterTabs(NSArray *models) {
    if (![models isKindOfClass:NSArray.class]) return models;
    BOOL hasComments = NO, removes = NO;
    for (id model in models) {
        if (DKHeaderTab(model) == DKCommentBaseTab) { hasComments = YES; break; }
    }
    if (!hasComments) return models;
    for (id model in models) {
        NSUInteger tab = DKHeaderTab(model);
        DKHeaderRecordTab(model, tab);
        if (DKHeaderTabMode(tab) == DKDisplayModeRemove) removes = YES;
    }
    if (!removes) return models;
    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:models.count];
    for (id model in models) {
        if (DKHeaderTabMode(DKHeaderTab(model)) != DKDisplayModeRemove) [filtered addObject:model];
    }
    gDKHeaderTabFilters++;
    return [filtered copy];
}

static void DKHeaderFadeTabs(IESSegmentedControl *control) {
    NSIndexSet *indexes = objc_getAssociatedObject(control, &kDKHeaderHiddenTabsKey);
    if (!indexes) return;
    for (UICollectionViewCell *cell in control.collectionView.visibleCells) {
        NSIndexPath *path = [control.collectionView indexPathForCell:cell];
        DKAdjustFade(cell.contentView, path && [indexes containsIndex:path.item] ? 0.0 : 1.0, CGSizeZero);
    }
    UIView *indicator = DKHeaderObject(control, @"segmentedIndicator");
    if ([indicator isKindOfClass:UIView.class]) {
        BOOL hidden = control.selectedIndex >= 0 && [indexes containsIndex:(NSUInteger)control.selectedIndex];
        DKAdjustFade(indicator, hidden ? 0.0 : 1.0, CGSizeZero);
    }
}

// 记录本评论分页控件上「隐藏」档的索引；非评论数据时还原本模块的淡出。
static void DKHeaderMarkTabs(id owner, id section, UIView *view) {
    if (!DKHeaderIsKind(view, @"IESSegmentedControl")) return;
    DKCommentHeaderState *state = objc_getAssociatedObject(owner, &kDKHeaderStateKey);
    if (!state) {
        state = [DKCommentHeaderState new];
        objc_setAssociatedObject(owner, &kDKHeaderStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.tabSection = section;
    id models = DKHeaderObject(DKHeaderObject(section, @"viewModel"), @"itemModelsArray");
    NSMutableIndexSet *hidden = [NSMutableIndexSet indexSet];
    BOOL matched = NO;
    if ([models isKindOfClass:NSArray.class]) {
        NSUInteger index = 0;
        for (id item in models) {
            NSUInteger tab = DKHeaderTab(item);
            if (tab == DKCommentBaseTab) matched = YES;
            else if (DKHeaderTabMode(tab) == DKDisplayModeHide) [hidden addIndex:index];
            index++;
        }
    }
    objc_setAssociatedObject(view, &kDKHeaderHiddenTabsKey, matched ? [hidden copy] : [NSIndexSet indexSet], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKHeaderFadeTabs((IESSegmentedControl *)view);
    if (!matched) objc_setAssociatedObject(view, &kDKHeaderHiddenTabsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - 诊断

static NSString *DKHeaderModeText(DKDisplayMode mode) {
    return mode == DKDisplayModeRemove ? @"移除" : mode == DKDisplayModeHide ? @"隐藏" : @"显示";
}

NSString *DKCommentHeaderStatus(void) {
    NSMutableString *out = [NSMutableString string];
    DKCommentHeaderCatalogAppendStatus(out);
    [out appendFormat:@"Hook：%@ 顶部标签挂载同步=%@\n", gDKHeaderHooks ?: @"未安装", DKCommentTopTagsActive() ? @"开" : @"关"];
    DKCommentHeaderState *state = gDKHeaderLastState;
    if (state.cell) {
        [out appendFormat:@"通用业务区域：接管分支=%lu\n", (unsigned long)state.regions.count];
        UIView *leaf = state.leaf, *count = state.countLabel;
        [out appendFormat:@"最近顶部：业务=%@ 档位=%@ 收拢=%@ 单行高=%.1f 宿主高=%.1f 计数在行内=%@\n",
            leaf ? [NSString stringWithFormat:@"%@(%@ %@)", NSStringFromClass(leaf.class), state.identifier,
                DKCommentHeaderCatalogTitle(DKCommentHeaderCatalogTopTags, state.identifier) ?: @"未收录"] : @"(无)",
            DKHeaderModeText(state.mode), state.collapsed ? @"是" : @"否", state.retainedHeight, state.height,
            count ? @"是" : @"否"];
        if (leaf) {
            [out appendFormat:@"业务视图：hidden=%d 宿主请求=%d 可交互=%d 淡出=%.2f\n",
                leaf.hidden, DKHeaderHostHidden(leaf), leaf.userInteractionEnabled, DKAdjustFadeFactor(leaf)];
        }
        if (count) [out appendFormat:@"计数：frame=%@\n", NSStringFromCGRect(count.frame)];
    } else {
        [out appendString:@"最近顶部：(本进程未配置评论区顶部)\n"];
    }
    [out appendFormat:@"守门累计：业务视图 hidden 改写=%lu 计数 frame 校正=%lu 收拢中的计数=%lu 分页过滤=%lu\n",
        (unsigned long)gDKHeaderHiddenBlocked, (unsigned long)gDKHeaderFramePinned,
        (unsigned long)gDKHeaderPinnedLabels, (unsigned long)gDKHeaderTabFilters];
    return out;
}

#pragma mark - Hook

%group DKCommentHeaderHooks
%hook DKCommentHeaderSection

- (void)setDidTopBarUpdate:(DKHeaderTopCallback)callback {
    DKCommentHeaderState *state = DKHeaderState(self);
    state.nativeTop = callback;
    if (!callback) { %orig(nil); return; }
    __weak DKCommentHeaderState *weakState = state;
    DKHeaderTopCallback wrapped = ^(BOOL onlyCount, BOOL hasBiz) {
        DKCommentHeaderState *current = weakState;
        current.onlyCount = onlyCount;
        current.hasBiz = hasBiz;
        current.hasTopState = YES;
        callback(current.collapsed ? current.countLabel != nil : onlyCount, current.collapsed ? NO : hasBiz);
    };
    %orig(wrapped);
}

- (void)setDidUpdateHeight:(DKHeaderHeightCallback)callback {
    DKCommentHeaderState *state = DKHeaderState(self);
    state.nativeHeight = callback;
    if (!callback) { %orig(nil); return; }
    __weak DKCommentHeaderState *weakState = state;
    DKHeaderHeightCallback wrapped = ^(double height) {
        DKCommentHeaderState *current = weakState;
        current.height = height;
        callback(DKHeaderEffectiveHeight(current, height));
    };
    %orig(wrapped);
}

- (double)currentHeight {
    double height = %orig;
    DKCommentHeaderState *state = DKHeaderState(self);
    state.height = height;
    return DKHeaderEffectiveHeight(state, height);
}

- (CGSize)sizeForItemAtIndex:(NSInteger)index model:(id)model collectionViewSize:(CGSize)size {
    CGSize result = %orig;
    DKCommentHeaderState *state = DKHeaderState(self);
    if (state.model == model && state.collapsed) result.height = state.retainedHeight;
    return result;
}

- (void)configCell:(UICollectionViewCell *)cell index:(NSInteger)index model:(id)model {
    DKCommentHeaderState *state = DKHeaderState(self);
    if (state.model != model || state.cell != cell) {
        DKHeaderRemoveRegions(state, nil);
        DKHeaderApplyLeaf(state.leaf, DKDisplayModeShow);
        state.leaf = nil;
        DKHeaderPinCount(state.countLabel, nil, 0.0);
        state.countLabel = nil;
        state.retainedHeight = 0.0;
        if (state.collapsed) DKHeaderScheduleLayout(state);
        state.collapsed = NO;
    }
    state.cell = cell;
    state.model = model;
    objc_setAssociatedObject(cell, &kDKHeaderStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    [self currentHeight];
    DKHeaderSync(state);
}
%end

%hook DKCommentHeaderCell
- (void)layoutSubviews {
    %orig;
    DKCommentHeaderState *state = objc_getAssociatedObject(self, &kDKHeaderStateKey);
    if (state.cell == self) DKHeaderSync(state);
}
%end

%hook DKCommentHeaderInner
- (UIView *)segmentedControlForSectionController:(id)section {
    UIView *view = %orig;
    DKHeaderMarkTabs(self, section, view);
    return view;
}
- (double)autoFullScreen_topContainerTotalHeight {
    double height = %orig;
    DKCommentHeaderState *state = objc_getAssociatedObject(self, &kDKHeaderStateKey);
    return state.collapsed ? state.retainedHeight + [self heightForSegmentedControl] : height;
}
- (double)pinchFullScreen_topContainerTotalHeight {
    double height = %orig;
    DKCommentHeaderState *state = objc_getAssociatedObject(self, &kDKHeaderStateKey);
    return state.collapsed ? state.retainedHeight + [self heightForSegmentedControl] : height;
}
%end
%end

// 组件挂载结束后同步所属顶部，覆盖未知业务分支晚到或替换的情况。
%group DKHeaderRegionMount
%hook DKHeaderComponentContainer
- (void)didRender {
    %orig;
    if (DKCommentTopTagsActive()) DKHeaderNoteMount([self mountedView]);
}
%end
%end

// 业务视图与计数 label 的写入点守门；每个宿主类单独成组，类存在才安装。
%group DKHeaderSearchGuard
%hook DKHeaderSearchView
- (void)setHidden:(BOOL)hidden { %orig(DKHeaderGuardHidden(self, hidden)); }
%end
%end

%group DKHeaderLunaGuard
%hook DKHeaderLunaView
- (void)setHidden:(BOOL)hidden { %orig(DKHeaderGuardHidden(self, hidden)); }
%end
%end

%group DKHeaderPOIGuard
%hook DKHeaderPOIView
- (void)setHidden:(BOOL)hidden { %orig(DKHeaderGuardHidden(self, hidden)); }
%end
%end

%group DKHeaderTemplateGuard
%hook DKHeaderTemplateView
- (void)setHidden:(BOOL)hidden { %orig(DKHeaderGuardHidden(self, hidden)); }
%end
%end

%group DKHeaderSeriesGuard
%hook DKHeaderSeriesView
- (void)setHidden:(BOOL)hidden { %orig(DKHeaderGuardHidden(self, hidden)); }
%end
%end

%group DKHeaderCountGuard
%hook DKHeaderCountLabel
- (void)setFrame:(CGRect)frame { %orig(DKHeaderGuardCountFrame(self, frame)); }
%end
%end

%hook AWETabContainerSectionViewModel
- (NSArray *)itemModelsArray {
    return DKHeaderFilterTabs(%orig);
}
%end

%hook IESSegmentedControl
- (void)layoutSubviews {
    %orig;
    DKHeaderFadeTabs(self);
}
- (void)updateSelectedItemWithIndex:(NSInteger)index animated:(BOOL)animated {
    %orig;
    DKHeaderFadeTabs(self);
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)collection cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = %orig;
    NSIndexSet *indexes = objc_getAssociatedObject(self, &kDKHeaderHiddenTabsKey);
    if (indexes) DKAdjustFade(cell.contentView, [indexes containsIndex:path.item] ? 0.0 : 1.0, CGSizeZero);
    return cell;
}
%end

%ctor {
    NSMutableArray<NSString *> *installed = [NSMutableArray array];
    Class section = NSClassFromString(@"AWECommentPanelHeaderSwiftImpl.CommentPanelHeaderSectionController");
    Class cell = NSClassFromString(@"AWECommentPanelHeaderSwiftImpl.CommentPanelHeaderNewCell");
    Class inner = NSClassFromString(@"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController");
    if (section && cell && inner) {
        %init(DKCommentHeaderHooks, DKCommentHeaderSection=section, DKCommentHeaderCell=cell, DKCommentHeaderInner=inner);
        [installed addObject:@"顶部"];
        Class componentContainer = NSClassFromString(@"AWERLComponentContainer");
        if (class_getInstanceMethod(componentContainer, @selector(didRender))
            && class_getInstanceMethod(componentContainer, @selector(mountedView))) {
            %init(DKHeaderRegionMount, DKHeaderComponentContainer=componentContainer);
            [installed addObject:@"业务容器挂载"];
        }
        Class search = NSClassFromString(@"AWECommentSearchAnchorView");
        if (search) { %init(DKHeaderSearchGuard, DKHeaderSearchView=search); [installed addObject:@"搜索守门"]; }
        Class luna = NSClassFromString(@"AWECommentGuideLunaAnchorView");
        if (luna) { %init(DKHeaderLunaGuard, DKHeaderLunaView=luna); [installed addObject:@"汽水守门"]; }
        Class poi = NSClassFromString(@"AWEPOIEntryAnchorView");
        if (poi) { %init(DKHeaderPOIGuard, DKHeaderPOIView=poi); [installed addObject:@"POI守门"]; }
        Class series = NSClassFromString(@"AWEShowPlayletCommentHeaderView");
        if (series) { %init(DKHeaderSeriesGuard, DKHeaderSeriesView=series); [installed addObject:@"合集守门"]; }
        Class tpl = NSClassFromString(kDKHeaderTemplateClass);
        if (tpl) { %init(DKHeaderTemplateGuard, DKHeaderTemplateView=tpl); [installed addObject:@"模板守门"]; }
        Class count = NSClassFromString(kDKHeaderCountLabelClass);
        if (count) { %init(DKHeaderCountGuard, DKHeaderCountLabel=count); [installed addObject:@"计数守门"]; }
    }
    %init;
    [installed addObject:@"分页"];
    gDKHeaderHooks = [installed componentsJoinedByString:@" "];
}
