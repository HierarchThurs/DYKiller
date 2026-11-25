// DKProgressPlayedOnly.xm — 进度条只显示已播段。

#import "DKProgressPlayedOnly.h"
#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

static NSHashTable<AWEFeedProgressSlider *> *gDKPlayedOnlySliders;

// 对整宽轨道挂透明 mask 而非改原生 alpha/hidden/frame：不干扰抖音自己写轨道状态，拖动假进度条保持原生。
static UIView *DKProgressPlayedOnlyTrack(AWEFeedProgressSlider *slider) {
    return [slider respondsToSelector:@selector(sliderRightView)] ? slider.sliderRightView : nil;
}

static void DKProgressPlayedOnlyApply(AWEFeedProgressSlider *slider) {
    DKAdjustFade(DKProgressPlayedOnlyTrack(slider), DKPrefBool(DKKeyProgressPlayedOnly) ? 0.0 : 1.0, CGSizeZero);
}

static void DKProgressPlayedOnlyRefresh(void) {
    for (AWEFeedProgressSlider *slider in gDKPlayedOnlySliders.allObjects) {
        DKProgressPlayedOnlyApply(slider);
    }
}

NSString *DKProgressPlayedOnlyStatus(void) {
    NSArray<AWEFeedProgressSlider *> *sliders = gDKPlayedOnlySliders.allObjects;
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"只显示已播=%@  已见进度条=%lu\n",
        DKPrefBool(DKKeyProgressPlayedOnly) ? @"开" : @"关", (unsigned long)sliders.count];
    for (AWEFeedProgressSlider *slider in sliders) {
        if (!slider.window) continue;
        UIView *track = DKProgressPlayedOnlyTrack(slider);
        [out appendFormat:@"  进度条 frame=%@ alpha=%.2f  轨道=%@ frame=%@ 底色=%@ 遮罩系数=%.2f\n",
            NSStringFromCGRect(slider.frame), slider.alpha, track ? NSStringFromClass(track.class) : @"无",
            track ? NSStringFromCGRect(track.frame) : @"-", (id)track.backgroundColor ?: @"(nil)",
            DKAdjustFadeFactor(track)];
    }
    return out;
}

%hook AWEFeedProgressSlider

- (void)layoutSubviews {
    %orig;
    if (!gDKPlayedOnlySliders) gDKPlayedOnlySliders = [NSHashTable weakObjectsHashTable];
    [gDKPlayedOnlySliders addObject:self];
    DKProgressPlayedOnlyApply(self);
}

%end

%ctor {
    %init;
    DKSettingsRegister(DKKeyProgressPlayedOnly, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyProgressPlayedOnly, @"进度条只显示已播时长",
            @"进度条只显示已经播放的部分，不显示未播放的轨道；播放中与暂停时生效，拖动时仍显示完整进度条。"
            @"只作用于抖音正在显示的进度条：较短的视频默认不显示进度条，仍不显示；开启「进度条常显」后所有视频都按此显示。");
        return DKSettingsOnChange(item, ^{
            DKProgressPlayedOnlyRefresh();
        });
    });
}
