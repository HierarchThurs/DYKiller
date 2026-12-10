// DKSettingsColor.m — 颜色设置项（固定色、十六进制、渐变颜色列表）与网页入口的构建。

#import "DKSettingsInternal.h"
#import "DKSettingsColorEditors.h"
#import "DKColorScheme.h"
#import "DKColorHex.h"
#import <objc/runtime.h>

static char kDKColorKeyKey;       // 行读写的颜色存值键
static char kDKColorAlphaKey;      // 行是否允许颜色自身 alpha

@implementation DKColorSample
@end

static NSString *DKColorDisplayValue(NSString *colorKey, BOOL gradient, BOOL allowsAlpha) {
    NSString *value = DKColorSchemeStoredColor(colorKey, gradient);
    if (allowsAlpha) return value;
    return DKColorHexNormalizeScheme(value, gradient, NULL)
        ?: (gradient ? DKColorSchemeDefaultGradient : DKColorSchemeDefaultColor);
}

static void DKColorRefreshDetails(NSString *colorKey, BOOL gradient) {
    DKSettingsEnumerateItems(DKSettingsCurrentPage(), ^(AWESettingItemModel *item) {
        if (![objc_getAssociatedObject(item, &kDKColorKeyKey) isEqual:colorKey]) return;
        BOOL allowsAlpha = [objc_getAssociatedObject(item, &kDKColorAlphaKey) boolValue];
        item.detail = DKColorDisplayValue(colorKey, gradient, allowsAlpha);
    });
}

static void DKColorCommit(NSString *colorKey, BOOL gradient, BOOL allowsAlpha, NSString *value, dispatch_block_t onChange) {
    DKSettingsValue *declaration = [DKSettingsValue colorWithKey:colorKey gradient:gradient];
    NSString *normalized = allowsAlpha ? DKColorHexNormalizeSchemeAlpha(value, gradient, NULL)
                                        : DKColorHexNormalizeScheme(value, gradient, NULL);
    id canonical = [declaration normalize:normalized reason:NULL];
    if (![canonical isKindOfClass:NSString.class]) return;
    [declaration writeValue:canonical toStore:NSUserDefaults.standardUserDefaults];
    DKColorRefreshDetails(colorKey, gradient);
    DKSettingsReloadCurrentPage();
    if (onChange) onChange();
}

static void DKColorPresent(UIViewController *presenter, UIViewController *editor) {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:editor];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:navigation animated:YES completion:nil];
}

typedef void (^DKColorEditor)(UIViewController *presenter, NSString *current, void (^commit)(NSString *value));


static AWESettingItemModel *DKColorItem(NSString *identifier, NSString *colorKey, NSString *title, BOOL gradient,
                                        DKColorSample *sample, DKColorEditor editor) {
    BOOL allowsAlpha = sample.alphaEditable;
    AWESettingItemModel *item = DKMakeAction(identifier, title, DKColorDisplayValue(colorKey, gradient, allowsAlpha),
        ^(AWESettingItemModel *sender, UIViewController *presenter) {
            dispatch_block_t onChange = DKSettingsItemOnChange(sender);
            NSString *current = DKColorDisplayValue(colorKey, gradient, allowsAlpha);
            editor(presenter, current, ^(NSString *value) {
                DKColorCommit(colorKey, gradient, allowsAlpha, value, onChange);
            });
        });
    objc_setAssociatedObject(item, &kDKColorKeyKey, colorKey, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(item, &kDKColorAlphaKey, @(allowsAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return item;
}

static AWESettingItemModel *DKColorDeclared(AWESettingItemModel *item, NSString *colorKey, BOOL gradient) {
    NSString *fallback = gradient ? DKColorSchemeDefaultGradient : DKColorSchemeDefaultColor;
    return DKSettingsWithValues(item, @[ [DKSettingsValue colorWithKey:colorKey gradient:gradient] ],
        ^NSString *(NSArray *values, __unused BOOL brief) {
            return [values.firstObject isKindOfClass:NSString.class] ? values.firstObject : fallback;
        });
}

AWESettingItemModel *DKMakeColorPicker(NSString *key, NSString *title, DKColorSample *sample) {
    AWESettingItemModel *item = DKColorItem(key, key, title, NO, sample, ^(UIViewController *presenter, NSString *current,
                                                                   void (^commit)(NSString *)) {
        DKSettingsPresentSystemColorPicker(presenter, title, current, sample.alphaEditable, commit);
    });
    return DKColorDeclared(item, key, NO);
}

AWESettingItemModel *DKMakeColorHexInput(NSString *identifier, NSString *colorKey, NSString *title, DKColorSample *sample) {
    AWESettingItemModel *item = DKColorItem(identifier, colorKey, title, NO, sample, ^(UIViewController *presenter, NSString *current,
                                                                             void (^commit)(NSString *)) {
        DKColorPresent(presenter, [[DKColorTextController alloc] initWithTitle:title value:current sample:sample
                                                                    completion:commit]);
    });
    return DKSettingsWithoutBackup(item);
}

#pragma mark - 渐变颜色列表

static const NSUInteger kDKGradientMinimum = 2;
static const NSUInteger kDKGradientMaximum = 8;

// 存值逐色拆成 #RRGGBB；不透明度整条共用，另按第一色读取。
static NSArray<NSString *> *DKGradientColors(NSString *key) {
    NSString *colors = DKColorHexNormalizeScheme(DKColorSchemeStoredColor(key, YES), YES, NULL) ?: DKColorSchemeDefaultGradient;
    return [colors componentsSeparatedByString:@","];
}

static NSInteger DKGradientAlphaPercent(NSString *key, BOOL allowsAlpha) {
    NSString *first = [DKColorSchemeStoredColor(key, YES) componentsSeparatedByString:@","].firstObject;
    NSString *canonical = allowsAlpha ? DKColorHexNormalizeAlpha(first) : nil;
    if (!canonical) return 100;
    unsigned int alpha = 255;
    [[NSScanner scannerWithString:[canonical substringWithRange:NSMakeRange(1, 2)]] scanHexInt:&alpha];
    return lround(alpha / 2.55);
}

static void DKGradientWrite(NSString *key, NSArray<NSString *> *colors, NSInteger alphaPercent) {
    unsigned int alpha = (unsigned int)lround(MIN(MAX(alphaPercent, 0), 100) * 2.55);
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:colors.count];
    for (NSString *color in colors) {
        NSString *rgb = DKColorHexNormalize(color);
        if (rgb) [parts addObject:[NSString stringWithFormat:@"#%02X%@", alpha, [rgb substringFromIndex:1]]];
    }
    DKSettingsValue *declaration = [DKSettingsValue colorWithKey:key gradient:YES];
    id canonical = [declaration normalize:[parts componentsJoinedByString:@","] reason:NULL];
    if ([canonical isKindOfClass:NSString.class]) [declaration writeValue:canonical toStore:NSUserDefaults.standardUserDefaults];
}

// 行图标：实心色点，带一圈中性描边以便在卡片底色上分辨浅色与深色。
static UIImage *DKGradientSwatch(NSString *rgb) {
    CGFloat side = 20.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    UIImage *image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        UIBezierPath *dot = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1.0, 1.0, side - 2.0, side - 2.0)];
        [DKColorSchemeRGB(rgb) setFill];
        [dot fill];
        [[UIColor colorWithWhite:0.5 alpha:0.35] setStroke];
        dot.lineWidth = 1.0;
        [dot stroke];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static NSString *DKGradientPickerValue(NSString *rgb) {
    NSString *canonical = DKColorHexNormalize(rgb) ?: DKColorSchemeDefaultColor;
    return [@"#FF" stringByAppendingString:[canonical substringFromIndex:1]];
}

AWESettingItemModel *DKMakeColorGradientInput(NSString *key, NSString *title, DKColorSample *sample) {
    BOOL allowsAlpha = sample.alphaEditable;
    DKSettingsList *list = [DKSettingsList listWithRead:^NSArray<NSString *> *{
        return DKGradientColors(key);
    } write:^(NSArray<NSString *> *values) {
        DKGradientWrite(key, values, DKGradientAlphaPercent(key, allowsAlpha));
    }];
    __weak DKSettingsList *weakList = list;
    list.row = ^AWESettingItemModel *(NSString *rgb) {
        AWESettingItemModel *row = DKMakeAction(key, rgb, @"", ^(AWESettingItemModel *sender, UIViewController *presenter) {
            DKSettingsList *owner = weakList;
            NSUInteger current = [owner indexOfRow:sender];
            NSArray<NSString *> *values = owner.values;
            if (current >= values.count) return;
            DKSettingsPresentSystemColorPicker(presenter, @"选择渐变颜色", DKGradientPickerValue(values[current]), NO, ^(NSString *hex) {
                DKSettingsList *target = weakList;
                NSUInteger index = [target indexOfRow:sender];
                NSString *picked = DKColorHexNormalize(hex);
                NSArray<NSString *> *latest = target.values;
                if (!picked || index >= latest.count || [latest[index] isEqualToString:picked]) return;
                [target replaceValueAtIndex:index withValue:picked];
            });
        });
        row.specificIconImage = DKGradientSwatch(rgb);
        return row;
    };
    list.addTitle = @"添加颜色";
    list.maximumCount = kDKGradientMaximum;
    list.removable = ^BOOL(__unused NSString *value, NSArray<NSString *> *values) {
        return values.count > kDKGradientMinimum;
    };

    AWESettingItemModel *anchor = DKMakeAction(key, title, @"", ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
        NSArray<NSString *> *values = weakList.values;
        if (values.count >= kDKGradientMaximum) return;
        DKSettingsPresentSystemColorPicker(presenter, @"添加颜色", DKGradientPickerValue(values.lastObject), NO, ^(NSString *hex) {
            NSString *picked = DKColorHexNormalize(hex);
            if (picked) [weakList addValue:picked];
        });
    });

    if (allowsAlpha) {
        __weak AWESettingItemModel *weakAnchor = anchor;
        list.trailing = ^NSArray<AWESettingItemModel *> *(__unused NSArray<NSString *> *values) {
            NSString *(^percent)(NSInteger) = ^NSString *(NSInteger value) { return [NSString stringWithFormat:@"%ld%%", (long)value]; };
            AWESettingItemModel *opacity = DKMakeAction([key stringByAppendingString:@"#alpha"], @"不透明度",
                percent(DKGradientAlphaPercent(key, YES)), ^(AWESettingItemModel *sender, __unused UIViewController *presenter) {
                DKSettingsPresentSlider(sender, @"不透明度", @"整条渐变共用一个不透明度。", 0, 100, DKGradientAlphaPercent(key, YES),
                                        percent, nil, ^(NSInteger value, BOOL finish) {
                    DKGradientWrite(key, DKGradientColors(key), value);
                    if (finish) {
                        sender.detail = percent(value);
                        if ([sender respondsToSelector:@selector(refreshCell)]) [sender refreshCell];
                    }
                    dispatch_block_t onChange = DKSettingsItemOnChange(weakAnchor);
                    if (onChange) onChange();
                });
            });
            opacity.svgIconImageName = @"ic_eyeslash_outlined_20";
            return @[ opacity ];
        };
    }
    return DKColorDeclared(DKSettingsWithList(anchor, list), key, YES);
}

AWESettingItemModel *DKMakeWebLink(NSString *key, NSString *title, NSString *url) {
    NSURL *target = [NSURL URLWithString:url];
    AWESettingItemModel *item = DKMakeAction(key, title, @"", ^(__unused AWESettingItemModel *sender, __unused UIViewController *presenter) {
        if (target) [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
    });
    return DKSettingsWithoutBackup(item);
}
