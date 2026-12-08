// DKElementStackHooks.xm — 播放交互层与直播预览元素栈的统一布局入口，各功能在此挂载并各自判定目标栈。

#import "DouyinHeaders.h"
#import "DKInfoAppearance.h"
#import "DKInfoLongPressCopy.h"
#import "DKInteractionAppearance.h"
#import "DKPlaybackClean.h"
#import "DKPublishInfo.h"
#import "DKRelatedBarBackground.h"
#import "DKRelatedBarOffset.h"

%hook AWEElementStackView

- (void)layoutSubviews {
    // 行的显隐在布局前落定，栈按最终的可见行排布一次。
    DKPlaybackCleanApplyStack(self);
    %orig;
    DKInteractionAppearanceApplyStack(self);
    DKInfoAppearanceApplyStack(self);
    DKInfoLongPressCopyApplyStack(self);
    DKPublishInfoApplyStack(self);
    DKRelatedBarOffsetApplyStack(self);
    DKRelatedBarBackgroundApplyStack(self);
}

%end

%hook IESLiveStackView

- (void)layoutSubviews {
    %orig;
    DKInfoAppearanceApplyLiveStack(self);
}

%end

%hook AWEBaseElementView

// 元素在已有行内换内容时（如解除静音后「取消静音」换成音乐组件）行尺寸不变，抖音不重排栈。
- (void)didAddSubview:(UIView *)subview {
    %orig;
    UIView *stack = self.superview;
    if ([stack isKindOfClass:%c(AWEElementStackView)]) [stack setNeedsLayout];
}

%end
