// DKHideMusicInfo.xm — 文案下方「去汽水听」音乐信息栏的移除闸门（开关由播放页精简注册）。

#import "DouyinHeaders.h"
#import "DKUtils.h"
#import "DKKeys.h"

%hook AWEPlayInteractionViewController

- (BOOL)hideMusicInfo {
    if (DKPrefDisplayMode(DKKeyPlaybackMusicInfoMode) == DKDisplayModeRemove) return YES;
    return %orig;
}

%end
