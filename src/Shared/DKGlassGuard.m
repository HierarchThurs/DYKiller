// DKGlassGuard.m — 守卫表与系统可用性判定：低系统清掉已持久化的受守卫键值。

#import "DKGlassGuard.h"
#import "DKKeys.h"

static NSSet<NSString *> *DKGlassGatedKeySet(void) {
    static NSSet<NSString *> *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithObjects:
               DKKeyCommentGlass,
               DKKeyCommentGlassClear,
               DKKeySharePanelGlass,
               DKKeySharePanelGlassClear,
               DKKeyFeedMenuGlass,
               DKKeyFeedMenuGlassClear,
               DKKeyInnerNotiGlass,
               DKKeyInnerNotiGlassClear,
               DKKeyInnerNotiCorner,
               DKKeyTipsGlass,
               DKKeyTipsGlassClear,
               DKKeyChatInputGlass,
               DKKeyChatInputGlassClear,
               DKKeyChatTopCustomPage,
               DKKeyChatTopBlur,
               DKKeyChatTopCenter,
               DKKeyChatTopStreakPosition,
               DKKeyChatTopOnlinePosition,
               DKKeyNoteDetailGlass,
               DKKeyNoteDetailGlassClear,
               DKKeyListenFeedGlass,
               DKKeyListenFeedGlassClear,
               DKKeyTopBarGlass,
               DKKeyTopBarGlassClear,
               DKKeyTopBarGlassHeight,
               DKKeyTopBarGlassLength,
               DKKeyGlassTabBar,
               DKKeyGlassTabBarClear,
               DKKeyGlassTabBarPadPosition,
               DKKeyGlassTabBarCapsuleHeight,
               DKKeyGlassTabBarCapsuleLength,
               DKKeyGlassTabBarPlusSize,
               DKKeyGlassTabBarCollapse,
               DKKeyGlassTabBarCollapseHideDot,
               DKKeyAudioVizPosition,
               DKKeyAudioVizStyle,
               DKKeyMediaSaveGlass,
               DKKeyMediaSaveGlassClear,
               DKKeySettingsPageGlass,
               nil];
    });
    return set;
}

BOOL DKGlassOSAvailable(void) {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (@available(iOS 26.0, *)) {
            available = YES;
        } else {
            available = NO;
        }
    });
    return available;
}

BOOL DKGlassIsGatedKey(NSString *key) {
    return key.length && [DKGlassGatedKeySet() containsObject:key];
}

BOOL DKGlassHasCompatRenderer(NSString *key) {
    static NSSet<NSString *> *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithObjects:
               DKKeySettingsPageGlass,
               DKKeyTopBarGlass, DKKeyTopBarGlassClear,
               DKKeyTopBarGlassHeight, DKKeyTopBarGlassLength,
               DKKeyGlassTabBar, DKKeyGlassTabBarClear,
               DKKeyGlassTabBarCapsuleHeight, DKKeyGlassTabBarCapsuleLength,
               DKKeyGlassTabBarPlusSize,
               nil];
    });
    return key.length && [set containsObject:key];
}

// 低系统清除已持久化的受守卫键值，避免设置项显示为开或在升级后自动激活。
static void DKGlassResetPrefsIfUnsupported(void) {
    if (DKGlassOSAvailable()) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in DKGlassGatedKeySet()) {
        // Top/bottom bar glass now has a UIKit blur/highlight fallback on iOS 14–25.
        if (DKGlassHasCompatRenderer(key)) continue;
        [defaults removeObjectForKey:key];
    }
    [defaults synchronize];
}

__attribute__((constructor))
static void DKGlassGuardCtor(void) {
    DKGlassResetPrefsIfUnsupported();
}
