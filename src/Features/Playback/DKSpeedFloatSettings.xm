// DKSpeedFloatSettings.xm — 倍速悬浮按钮的设置项：开关、可排序的倍速档位与按钮图标。

#import "DKPlaybackSpeed.h"
#import "DKSpeedFloatButton.h"
#import "DKSpeedFloatIcon.h"
#import "DKKeys.h"
#import "DKSettings.h"

static NSArray<NSString *> *DKSpeedListValues(void) {
    NSMutableArray<NSString *> *values = [NSMutableArray array];
    for (NSNumber *speed in DKSpeedFloatSpeeds()) [values addObject:DKSpeedStoredText(speed.doubleValue)];
    return values;
}

static NSString *DKSpeedListDescribe(NSString *stored) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSString *part in [(stored.length ? stored : DKSpeedFloatDefaultList) componentsSeparatedByString:@","]) {
        NSNumber *speed = DKSpeedParse(part, NULL);
        if (speed) [texts addObject:DKSpeedDisplayText(speed.doubleValue)];
    }
    return [texts componentsJoinedByString:@"、"];
}

// 输入一个倍速：不合法或被 accept 拒绝时保留输入、带上原因重新弹出。
static void DKSpeedPromptInput(UIViewController *presenter, NSString *title, NSString *draft, NSString *problem,
                               BOOL (^accept)(NSNumber *speed, NSString **reason)) {
    if (!presenter.view.window) return;
    NSString *hint = @"大于 0 的整数或小数。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:problem ? [NSString stringWithFormat:@"%@\n%@", problem, hint] : hint preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeDecimalPad;
        field.placeholder = @"如 1.75";
        field.text = draft;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        // 部分地区的小数键盘给出逗号。
        NSString *text = [weakAlert.textFields.firstObject.text stringByReplacingOccurrencesOfString:@"," withString:@"."] ?: @"";
        NSString *reason = nil;
        NSNumber *speed = DKSpeedParse(text, &reason);
        if (speed && accept(speed, &reason)) return;
        dispatch_async(dispatch_get_main_queue(), ^{ DKSpeedPromptInput(presenter, title, text, reason, accept); });
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static BOOL DKSpeedListAccepts(NSArray<NSString *> *values, NSNumber *speed, NSString **reason) {
    if (![values containsObject:DKSpeedStoredText(speed.doubleValue)]) return YES;
    if (reason) *reason = @"已有这个倍速";
    return NO;
}

// 以 1.0x 为中线：小于 1 的从 1.0x 起向上越过所有比它大的档位，大于 1 的从 1.0x 起向下越过所有比它小的档位。
static NSUInteger DKSpeedInsertionIndex(NSString *value, NSArray<NSString *> *values) {
    double speed = value.doubleValue;
    NSUInteger normal = [values indexOfObjectPassingTest:^BOOL(NSString *item, __unused NSUInteger i, __unused BOOL *stop) {
        return DKSpeedEqual(item.doubleValue, 1.0);
    }];
    if (normal == NSNotFound) return values.count;
    NSUInteger index = normal;
    if (speed < 1.0) {
        while (index > 0 && speed < values[index - 1].doubleValue) index--;
        return index;
    }
    index = normal + 1;
    while (index < values.count && speed > values[index].doubleValue) index++;
    return index;
}

static NSArray<NSString *> *DKSpeedDefaultValues(void) {
    NSMutableArray<NSString *> *values = [NSMutableArray array];
    for (NSString *part in [DKSpeedFloatDefaultList componentsSeparatedByString:@","]) {
        NSNumber *speed = DKSpeedParse(part, NULL);
        if (speed) [values addObject:DKSpeedStoredText(speed.doubleValue)];
    }
    return values;
}

static AWESettingItemModel *DKMakeSpeedList(void) {
    DKSettingsList *list = [DKSettingsList listWithRead:^NSArray<NSString *> *{
        return DKSpeedListValues();
    } write:^(NSArray<NSString *> *values) {
        [NSUserDefaults.standardUserDefaults setObject:[values componentsJoinedByString:@","] forKey:DKKeySpeedFloatList];
    }];
    __weak DKSettingsList *weakList = list;
    list.row = ^AWESettingItemModel *(NSString *value) {
        double speed = value.doubleValue;
        BOOL normal = DKSpeedEqual(speed, 1.0);
        void (^onTap)(AWESettingItemModel *, UIViewController *) = nil;
        if (!normal) {
            onTap = ^(AWESettingItemModel *sender, UIViewController *presenter) {
                DKSettingsList *owner = weakList;
                NSUInteger current = [owner indexOfRow:sender];
                NSArray<NSString *> *values = owner.values;
                if (current >= values.count) return;
                DKSpeedPromptInput(presenter, @"修改倍速", values[current], nil, ^BOOL(NSNumber *picked, NSString **reason) {
                    DKSettingsList *target = weakList;
                    NSUInteger index = [target indexOfRow:sender];
                    NSArray<NSString *> *latest = target.values;
                    if (index >= latest.count) return YES;
                    NSString *text = DKSpeedStoredText(picked.doubleValue);
                    if ([text isEqualToString:latest[index]]) return YES;
                    if (!DKSpeedListAccepts(latest, picked, reason)) return NO;
                    [target replaceValueAtIndex:index withValue:text];
                    return YES;
                });
            };
        }
        AWESettingItemModel *row = DKMakeAction(DKKeySpeedFloatList, DKSpeedDisplayText(speed), normal ? @"正常" : @"", onTap);
        row.svgIconImageName = @"ic_speed_outlined_20";
        return row;
    };
    list.addTitle = @"添加倍速";
    list.maximumCount = DKSpeedFloatMaximumCount;
    list.insertionIndex = ^NSUInteger(NSString *value, NSArray<NSString *> *values) {
        return DKSpeedInsertionIndex(value, values);
    };
    list.removable = ^BOOL(NSString *value, __unused NSArray<NSString *> *values) {
        return !DKSpeedEqual(value.doubleValue, 1.0);
    };
    list.trailing = ^NSArray<AWESettingItemModel *> *(__unused NSArray<NSString *> *values) {
        AWESettingItemModel *reset = DKMakeAction([DKKeySpeedFloatList stringByAppendingString:@"#reset"], @"恢复默认倍速", @"",
            ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认倍速？"
                    message:[NSString stringWithFormat:@"倍速档位将恢复为 %@。", DKSpeedListDescribe(DKSpeedFloatDefaultList)]
                    preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive
                    handler:^(__unused UIAlertAction *action) { [weakList setValues:DKSpeedDefaultValues()]; }]];
                [presenter presentViewController:alert animated:YES completion:nil];
            });
        reset.svgIconImageName = @"ic_trash_outlined_20";
        return @[ DKSettingsWithoutBackup(DKSettingsMarkDestructive(reset)) ];
    };

    AWESettingItemModel *anchor = DKMakeAction(DKKeySpeedFloatList, @"倍速档位", @"",
        ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
            DKSpeedPromptInput(presenter, @"添加倍速", nil, nil, ^BOOL(NSNumber *picked, NSString **reason) {
                DKSettingsList *owner = weakList;
                NSArray<NSString *> *values = owner.values;
                if (values.count >= DKSpeedFloatMaximumCount) return YES;
                if (!DKSpeedListAccepts(values, picked, reason)) return NO;
                [owner addValue:DKSpeedStoredText(picked.doubleValue)];
                return YES;
            });
        });
    DKSettingsWithValues(anchor, @[ [DKSettingsValue stringWithKey:DKKeySpeedFloatList maxWidth:160] ],
        ^NSString *(NSArray *values, __unused BOOL brief) {
            return DKSpeedListDescribe([values[0] isKindOfClass:NSString.class] ? values[0] : nil);
        });
    DKSettingsOnChange(anchor, ^{ DKSpeedFloatSync(); });
    return DKSettingsWithInfo(DKSettingsWithList(anchor, list), [NSString stringWithFormat:
        @"悬浮按钮按这里自上而下的顺序切换倍速。点「添加倍速」输入大于 0 的数字，小于 1 的放在 1.0x 上方、大于 1 的放在下方，并按大小排进对应位置；点档位修改，按住右侧拖动柄排序，左滑删除。1.0x 不能删除，可以调整位置。"
        @"「恢复默认倍速」恢复为 %@。", DKSpeedListDescribe(DKSpeedFloatDefaultList)]);
}

%ctor {
    DKSettingsRegister(DKKeySpeedFloat, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeySpeedFloat, @"开启倍速悬浮按钮",
            @"在播放页显示一个倍速按钮，点按按「倍速档位」的顺序切到下一档并提示当前倍速；"
            @"默认仅对当前视频生效，可在下方开启「倍速持续生效」让切换后的倍速延续到后续视频。"
            @"按住拖动可移到屏幕两侧任意高度；直播、单图等抖音不提供倍速的内容，以及评论区、长按面板与清屏模式下自动隐藏。"), ^{
            DKSpeedClearStickyIfUnused();
            DKSpeedFloatSync();
        });
    });
    DKSettingsRegister(DKKeySpeedFloatForce, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeySpeedFloatForce, @"倍速持续生效",
            @"开启后，点击悬浮按钮切换的倍速会持续保持到后续视频，直到在悬浮按钮或长按面板选回 1.0x，"
            @"独立于「原生倍速持续生效」。关闭时，悬浮按钮切换的倍速仅对当前视频生效。"), ^{
            DKSpeedClearStickyIfUnused();
        });
    });
    DKSettingsRegister(DKKeySpeedFloatList, ^AWESettingItemModel *{
        return DKMakeSpeedList();
    });
    DKSettingsRegister(DKKeySpeedFloatIcon, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeySpeedFloatIcon, @"按钮图标", DKSpeedFloatIconImage() ? @"已自定义" : @"默认",
            ^(AWESettingItemModel *sender, UIViewController *presenter) {
                __weak AWESettingItemModel *weakSender = sender;
                DKSpeedFloatIconShowPicker(presenter, ^{
                    weakSender.detail = DKSpeedFloatIconImage() ? @"已自定义" : @"默认";
                    DKSettingsReloadCurrentPage();
                });
            });
        DKSettingsWithValues(item, @[ DKSpeedFloatIconValue() ], ^NSString *(NSArray *values, __unused BOOL brief) {
            return values[0] == NSNull.null ? @"默认" : @"已自定义";
        });
        DKSettingsOnChange(item, ^{ DKSpeedFloatIconReload(); });
        return DKSettingsWithInfo(item,
            @"用相册或文件里的图片替换默认图标，支持 GIF 动图；大小与透明度同样生效。点「恢复默认图标」删除自定义图片。");
    });
    DKSettingsRegister(DKKeySpeedFloatScale, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAdjustSlider(DKKeySpeedFloatScale, @"按钮大小",
            @"调整悬浮按钮的显示尺寸，默认图标与自定义图片均生效；100% 为默认大小。",
            ^(__unused NSInteger value) { DKSpeedFloatSync(); });
        return DKSettingsWithInfo(item,
            @"调整倍速悬浮按钮的大小，替换自定义图片或动图后同样生效；开启「扩展所有缩放与位移」后可调范围放宽，极小值保留最小可点击尺寸。");
    });
    DKSettingsRegister(DKKeySpeedFloatAlpha, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAdjustSlider(DKKeySpeedFloatAlpha, @"按钮透明度",
            @"调整悬浮按钮的不透明度，默认图标与自定义图片均生效；100% 为完全不透明。",
            ^(__unused NSInteger value) { DKSpeedFloatSync(); });
        return DKSettingsWithInfo(item,
            @"调整倍速悬浮按钮的不透明度，替换自定义图片或动图后同样生效；开启「扩展所有缩放与位移」后可调至 0%（完全透明但仍可点击和拖动）。");
    });
}
