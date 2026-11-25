// DKProgressContainerHooks.xm — 进度条容器 AWEDPlayerProgressContainerView 的统一布局入口。

#import "DouyinHeaders.h"
#import "DKProgressOffset.h"
#import "DKProgressTime.h"
#import "DKPlaybackOverlay.h"

%hook AWEDPlayerProgressContainerView

- (void)layoutSubviews {
    %orig;
    DKPlaybackOverlayLayoutProgress(self);
    DKProgressTimeLayoutContainer(self);
    DKProgressOffsetLayoutContainer(self);
}

%end
