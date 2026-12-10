// DKPlaybackTopicSticker.xm — 移除播放页悬浮的话题贴纸，开关切换后即时刷新当前作品。

#import "DKPlaybackClean.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

static NSHashTable<AWEFeedStickerDisplayManager *> *gDKTopicStickerManagers;

static void DKTopicStickerTrackManager(AWEFeedStickerDisplayManager *manager) {
    if (!manager) return;
    if (!gDKTopicStickerManagers) gDKTopicStickerManagers = [NSHashTable weakObjectsHashTable];
    [gDKTopicStickerManagers addObject:manager];
}

static BOOL DKTopicStickerArrayHasHashtag(NSArray *stickers, Class modelClass) {
    if (!modelClass || ![stickers isKindOfClass:NSArray.class]) return NO;
    for (id sticker in stickers) {
        if ([sticker isKindOfClass:modelClass]) return YES;
    }
    return NO;
}

static BOOL DKTopicStickerManagerHasHashtag(AWEFeedStickerDisplayManager *manager) {
    if (!manager) return NO;
    Class handlerClass = %c(AWENewHashtagStickerDisplayHandler);
    if (handlerClass && [manager respondsToSelector:@selector(handlers)]) {
        NSArray *handlers = manager.handlers;
        if ([handlers isKindOfClass:NSArray.class]) {
            for (id handler in handlers) {
                if ([handler isKindOfClass:handlerClass]) return YES;
            }
        }
    }
    Class modelClass = %c(AWEInteractionHashtagStickerModel);
    if ([manager respondsToSelector:@selector(model)]) {
        AWEAwemeModel *model = manager.model;
        if ([model respondsToSelector:@selector(interactionStickers)]
            && DKTopicStickerArrayHasHashtag(model.interactionStickers, modelClass)) {
            return YES;
        }
    }
    if ([manager respondsToSelector:@selector(itemModel)]) {
        id itemModel = manager.itemModel;
        if ([itemModel respondsToSelector:@selector(interactionStickers)]
            && DKTopicStickerArrayHasHashtag([(AWEAwemeModel *)itemModel interactionStickers], modelClass)) {
            return YES;
        }
    }
    return NO;
}

static void DKTopicStickerRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKTopicStickerRefresh(); });
        return;
    }
    for (AWEFeedStickerDisplayManager *manager in gDKTopicStickerManagers.allObjects) {
        if (!DKTopicStickerManagerHasHashtag(manager)) continue;
        BOOL showing = [manager respondsToSelector:@selector(isShowingStickers)] && manager.isShowingStickers;
        BOOL inWindow = [manager respondsToSelector:@selector(stickerContainer)] && manager.stickerContainer.window != nil;
        BOOL pureMode = [manager respondsToSelector:@selector(isPureMode)] && manager.isPureMode;
        BOOL shouldShow = showing || (inWindow && !pureMode);
        if ([manager respondsToSelector:@selector(removeAllStickers)]) [manager removeAllStickers];
        if ([manager respondsToSelector:@selector(configHandlers)]) [manager configHandlers];
        if ([manager respondsToSelector:@selector(configAllHandlersData)]) [manager configAllHandlersData];
        if (shouldShow && [manager respondsToSelector:@selector(displayStickers)]) [manager displayStickers];
    }
}

NSString *DKPlaybackTopicStickerStatus(void) {
    NSArray<AWEFeedStickerDisplayManager *> *managers = gDKTopicStickerManagers.allObjects;
    NSUInteger hashtagCount = 0;
    for (AWEFeedStickerDisplayManager *manager in managers) {
        if (DKTopicStickerManagerHasHashtag(manager)) hashtagCount++;
    }
    return [NSString stringWithFormat:@"移除页面上话题=%@ 管理器=%lu 含话题=%lu\n",
            DKPrefBool(DKKeyPlaybackRemoveTopicSticker) ? @"开" : @"关",
            (unsigned long)managers.count, (unsigned long)hashtagCount];
}

%hook AWENewHashtagStickerDisplayHandler

+ (BOOL)canDisplaySticker:(id)sticker {
    if (DKPrefBool(DKKeyPlaybackRemoveTopicSticker)) return NO;
    return %orig;
}

%end

// 视频与图文配置贴纸都经 configHandlers 建立展示器，在此登记管理器，开关切换时据此刷新。
%hook AWEFeedStickerDisplayManager

- (void)configHandlers {
    DKTopicStickerTrackManager(self);
    %orig;
}

%end

%ctor {
    %init;
    DKSettingsRegister(DKKeyPlaybackRemoveTopicSticker, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyPlaybackRemoveTopicSticker, @"移除页面上话题",
            @"移除视频和图文播放页上悬浮的「# 话题」标签。开启后不显示、不响应点击，关闭后立即恢复。");
        return DKSettingsOnChange(item, ^{ DKTopicStickerRefresh(); });
    });
}
