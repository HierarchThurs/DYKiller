// DKFeedMenuNoPanel.xm — 长按作品不弹出长按面板。
// 各长按入口弹面板前都问 -[AWELongPressPanelManager shouldShowPanelWhenUserDidLongPressWithModel:referString:scene:]，返回 NO 时不弹。
// iPad 播放页「更多」按钮用同一判定一并不显示；屏幕两侧长按倍速是另一个手势，不经此判定。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"

%group DKFeedMenuNoPanelHooks

%hook AWELongPressPanelManager

- (BOOL)shouldShowPanelWhenUserDidLongPressWithModel:(id)model referString:(id)referString scene:(id)scene {
    return DKPrefBool(DKKeyFeedMenuNoPanel) ? NO : %orig;
}

%end

%end

%ctor {
    DKSettingsRegister(DKKeyFeedMenuNoPanel, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyFeedMenuNoPanel, @"长按不弹出长按面板",
                            @"开启后长按视频、图文或作品封面都不再弹出长按面板，iPad 播放页的「更多」按钮一并隐藏。屏幕两侧长按倍速不受影响。");
    });

    Class manager = NSClassFromString(@"AWELongPressPanelManager");
    if ([manager instancesRespondToSelector:@selector(shouldShowPanelWhenUserDidLongPressWithModel:referString:scene:)]) {
        %init(DKFeedMenuNoPanelHooks);
    }
}
