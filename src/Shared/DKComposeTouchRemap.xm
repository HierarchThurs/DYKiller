// DKComposeTouchRemap.xm — Compose 渲染视图布局挂钩与触控点重映射实现。

#import "DKComposeTouchRemap.h"

#import <objc/runtime.h>

@interface DKComposeRenderView : UIView @end
@interface DKComposeRowView : UIView @end

@interface DKComposeTouchRegion ()
@property (nonatomic) CGRect rect;
@property (nonatomic) CGPoint target;
@end

@implementation DKComposeTouchRegion
+ (instancetype)regionWithRect:(CGRect)rect target:(CGPoint)target
                    sourceView:(UIView *)sourceView touchView:(UIView *)touchView {
    DKComposeTouchRegion *region = [self new];
    region.rect = [sourceView convertRect:rect toView:touchView];
    region.target = [sourceView convertPoint:target toView:touchView];
    return region;
}
@end

static char kDKComposeRegionsKey;
static char kDKComposeRowLayoutObserverKey;
static char kDKComposeContentObserverKey;
static char kDKComposeContentPendingKey;
static NSMutableArray<void (^)(UIView *)> *gDKComposeObservers;

void DKComposeObserveRenderLayout(void (^observer)(UIView *)) {
    if (!gDKComposeObservers) gDKComposeObservers = [NSMutableArray array];
    [gDKComposeObservers addObject:[observer copy]];
}

void DKComposeSetRowLayoutObserver(UIView *row, void (^observer)(UIView *)) {
    if (row) objc_setAssociatedObject(row, &kDKComposeRowLayoutObserverKey, observer, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

void DKComposeSetContentObserver(UIView *renderView, void (^observer)(UIView *)) {
    if (renderView) objc_setAssociatedObject(renderView, &kDKComposeContentObserverKey, observer, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

// 视图释放时逐个移除子视图，此时已脱离窗口且不可再建立弱引用，只处理仍在窗口中的渲染视图。
static void DKComposeContentChanged(UIView *renderView) {
    if (!NSThread.isMainThread || !renderView.window) return;
    if (!objc_getAssociatedObject(renderView, &kDKComposeContentObserverKey)) return;
    if (objc_getAssociatedObject(renderView, &kDKComposeContentPendingKey)) return;
    objc_setAssociatedObject(renderView, &kDKComposeContentPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakView = renderView;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *view = weakView;
        if (!view) return;
        objc_setAssociatedObject(view, &kDKComposeContentPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        void (^observer)(UIView *) = objc_getAssociatedObject(view, &kDKComposeContentObserverKey);
        if (observer) observer(view);
    });
}

UIView *DKComposeTouchView(UIView *renderView) {
    for (UIView *view = renderView.superview; view; view = view.superview) {
        if ([NSStringFromClass(view.class) containsString:@"UserInputView"]) return view;
    }
    return nil;
}

void DKComposeSetTouchRegions(UIView *touchView, NSArray<DKComposeTouchRegion *> *regions) {
    if (touchView) objc_setAssociatedObject(touchView, &kDKComposeRegionsKey, regions, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

%group DKComposeHooks

%hook DKComposeRenderView
- (void)layoutSubviews {
    %orig;
    if (!NSThread.isMainThread) return;
    for (void (^observer)(UIView *) in gDKComposeObservers) observer(self);
}

- (void)didAddSubview:(UIView *)subview {
    %orig;
    DKComposeContentChanged(self);
}

- (void)willRemoveSubview:(UIView *)subview {
    %orig;
    DKComposeContentChanged(self);
}
%end

%hook UITouch
- (CGPoint)locationInView:(UIView *)view {
    CGPoint location = %orig;
    if (!view || !NSThread.isMainThread) return location;
    NSArray<DKComposeTouchRegion *> *regions = objc_getAssociatedObject(view, &kDKComposeRegionsKey);
    for (DKComposeTouchRegion *region in regions) {
        if (CGRectContainsPoint(region.rect, location)) return region.target;
    }
    return location;
}
%end

%end

%group DKComposeRowHooks
%hook DKComposeRowView
- (void)layoutSubviews {
    %orig;
    void (^observer)(UIView *) = objc_getAssociatedObject(self, &kDKComposeRowLayoutObserverKey);
    if (observer && NSThread.isMainThread) observer(self);
}
%end
%end

%ctor {
    Class renderClass = objc_getClass("DanceUICompose.ComposeRenderingUIViewImpl");
    if (renderClass) %init(DKComposeHooks, DKComposeRenderView=renderClass);
    Class rowClass = objc_getClass("DanceUI._RenderNodeLayerView");
    if (rowClass) %init(DKComposeRowHooks, DKComposeRowView=rowClass);
}
