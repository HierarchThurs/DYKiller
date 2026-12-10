// DKAutoPlay.xm — 自动连播：经抖音模块服务保持 iPhone 连播开启并触发推荐流组件激活，直播跳过时长改写连播下发配置。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"

static NSString *const kDKAutoPlayConfigKey = @"feed_auto_play_config";
static const NSInteger kDKAutoPlayLiveIdleDefault = 2;

// 本进程是否已向抖音模块服务提交过一次开启（触发 KMP 推荐流组件的首次开启订阅）。
static BOOL gDKAutoPlayActivated = NO;

static NSArray<NSNumber *> *DKAutoPlayLiveIdleChoices(void) {
    return @[ @3, @5, @10, @15 ];
}

static NSInteger DKAutoPlayLiveIdleSeconds(void) {
    NSArray<NSNumber *> *choices = DKAutoPlayLiveIdleChoices();
    NSNumber *stored = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyAutoPlayLiveIdle];
    NSInteger index = [stored isKindOfClass:NSNumber.class] ? stored.integerValue : kDKAutoPlayLiveIdleDefault;
    if (index < 0 || index >= (NSInteger)choices.count) index = kDKAutoPlayLiveIdleDefault;
    return choices[index].integerValue;
}

// 解析与长按面板相同的 AWEFeedModuleService 实例（iPad 走独立连播路径，此处跳过）。
static AWEFeedModuleService *DKAutoPlayFeedService(void) {
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) return nil;
    Class centerClass = NSClassFromString(@"HTSServiceCenter");
    if (![centerClass respondsToSelector:@selector(defaultCenter)]) return nil;
    HTSServiceCenter *center = [centerClass defaultCenter];
    Class serviceClass = NSClassFromString(@"AWEFeedModuleService");
    id service = serviceClass && [center respondsToSelector:@selector(getService:)] ? [center getService:serviceClass] : nil;
    return ([service respondsToSelector:@selector(setFeedIphoneAutoPlayState:)]
            && [service respondsToSelector:@selector(getFeedIphoneAutoPlayState)]) ? service : nil;
}

// 开关开：通过模块服务提交开启，冷启动即使持久态已开也提交一次以唤醒推荐流组件，仅从关改开时记录接管。
// 开关关：只撤回插件打开的那一次，用户自己在面板开的不动。
static void DKAutoPlaySync(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKAutoPlaySync(); });
        return;
    }
    AWEFeedModuleService *service = DKAutoPlayFeedService();
    if (!service) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (DKPrefBool(DKKeyAutoPlay)) {
        BOOL wasOn = [service getFeedIphoneAutoPlayState];
        if (wasOn && gDKAutoPlayActivated) return;
        if (!wasOn) [defaults setBool:YES forKey:DKKeyAutoPlayOwned];
        [service setFeedIphoneAutoPlayState:YES];
        gDKAutoPlayActivated = YES;
        return;
    }
    gDKAutoPlayActivated = NO;
    if (![defaults boolForKey:DKKeyAutoPlayOwned]) return;
    [defaults removeObjectForKey:DKKeyAutoPlayOwned];
    if ([service getFeedIphoneAutoPlayState]) [service setFeedIphoneAutoPlayState:NO];
}

// 下发配置是 JSON 字符串，KMP 首次读取后整进程缓存：开关开时连播总开关置开、直播停留改为所选时长，其余字段照旧。
static id DKAutoPlayPatchedConfig(id raw) {
    NSData *data = [raw isKindOfClass:NSString.class] ? [(NSString *)raw dataUsingEncoding:NSUTF8StringEncoding] : nil;
    NSDictionary *config = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![config isKindOfClass:NSDictionary.class]) return raw;
    NSMutableDictionary *patched = [config mutableCopy];
    patched[@"main_switch"] = @YES;
    patched[@"live_idle_second"] = @(DKAutoPlayLiveIdleSeconds());
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:patched options:0 error:NULL];
    return encoded ? [[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding] : raw;
}

%hook AWEKMPHostSettingsServiceImpl

- (id)getSettingsDictionaryJSONKey:(NSString *)key isAB:(BOOL)isAB default:(id)fallback {
    id config = %orig;
    if (!DKPrefBool(DKKeyAutoPlay) || ![key isKindOfClass:NSString.class] || ![key isEqualToString:kDKAutoPlayConfigKey]) return config;
    return DKAutoPlayPatchedConfig(config);
}

%end

// 推荐流连播组件加载完订阅后提交一次开启，确保冷启动首条即可激活。
%hook AWEFeedKMPAutoPlayComponent

- (void)containerDidLoad {
    %orig;
    if (DKPrefBool(DKKeyAutoPlay)) DKAutoPlaySync();
}

%end

// 面板开关与插件开关是同一状态的两个入口：插件开着时在面板关掉连播，插件开关随之关闭。
%hook AWELongPressPaneliPhoneAutoPlayViewModel

- (void)switchDidChange:(id)sender {
    BOOL turningOff = [sender respondsToSelector:@selector(isOn)] && ![(UISwitch *)sender isOn];
    %orig;
    if (!turningOff || !DKPrefBool(DKKeyAutoPlay)) return;
    gDKAutoPlayActivated = NO;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:NO forKey:DKKeyAutoPlay];
    [defaults removeObjectForKey:DKKeyAutoPlayOwned];
}

%end

%ctor {
    %init;

    DKSettingsRegister(DKKeyAutoPlay, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyAutoPlay, @"自动连播",
            @"开启后保持抖音自动连播为开：视频播完自动翻到下一条，直播、广告等按抖音原生规则停留后翻页。"
            @"长按面板里移除了自动连播入口时同样生效；在长按面板关闭自动连播会同时关闭本开关。"
            @"关闭本开关时，只撤回由本开关打开的连播，之后完全按抖音原生逻辑。"), ^{ DKAutoPlaySync(); });
    });
    DKSettingsRegister(DKKeyAutoPlayLiveIdle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoiceWithDefault(DKKeyAutoPlayLiveIdle, @"直播跳过时长",
            @[ @"3s", @"5s", @"10s", @"15s" ], kDKAutoPlayLiveIdleDefault);
        return DKSettingsNeedsRestart(DKSettingsWithInfo(item,
            @"自动连播翻到直播时，停留多久后翻到下一条。抖音原生为 10s，更改后需重启抖音生效。"));
    });
}
