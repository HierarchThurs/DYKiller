// DKSideBarSwipe.xm — 屏蔽最左侧频道右滑展开左侧栏，不影响点击入口与滑动关闭。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKUtils.h"

%hook AWELeftSideBarManager

- (BOOL)canShowLeftSideBarWithPanGesture:(id)identification {
    if (DKPrefBool(DKKeyBlockSideBarSwipe)) return NO;
    return %orig;
}

%end
