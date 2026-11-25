// DKPlusIcon.xm — 拍摄按钮自定义圆形图标：选图、圆形裁剪、PNG 持久化与设置弹窗。

#import "DKPlusIcon.h"
#import "DKIconCropper.h"
#import "DKGlassTabBar.h"
#import "DKTabBarAppearance.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"

#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

static char kDKPickerRelayKey;

// 备份恢复校验约束：正方形 PNG，边长 128–512。
static const NSUInteger kDKPlusIconMinSide = 128;
static const NSUInteger kDKPlusIconMaxSide = 512;
static const NSUInteger kDKPlusIconMaxBytes = 4 * 1024 * 1024;

static const CGFloat kDKPreviewSide = 88.0;
static const CGFloat kDKPreviewPadding = 8.0;
static const CGFloat kDKPreviewWidth = 250.0;

#pragma mark - 存储

// 磁盘文件作为唯一状态源；DKKeyPlusIcon 仅作设置项与备份标识。
static NSString *DKPlusIconPath(void) {
    static NSString *path = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *support = [NSSearchPathForDirectoriesInDomains(
            NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
        NSString *directory = [support stringByAppendingPathComponent:@"DYKiller"];
        [NSFileManager.defaultManager createDirectoryAtPath:directory
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:NULL];
        path = [directory stringByAppendingPathComponent:@"plus-icon.png"];
    });
    return path;
}

static UIImage *gCustomIcon = nil;
static BOOL gCustomIconLoaded = NO;

UIImage *DKPlusIconCustom(void) {
    if (!gCustomIconLoaded) {
        gCustomIconLoaded = YES;
        gCustomIcon = [UIImage imageWithContentsOfFile:DKPlusIconPath()];
    }
    return gCustomIcon;
}

// 写盘失败时内存也不改：界面显示的与磁盘上的必须是同一件事。
static void DKPlusIconStore(UIImage *icon) {
    NSString *path = DKPlusIconPath();
    if (!icon) {
        [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
        gCustomIconLoaded = YES;
        gCustomIcon = nil;
        return;
    }
    NSData *data = UIImagePNGRepresentation(icon);
    if (!data || ![data writeToFile:path atomically:YES]) return;
    gCustomIconLoaded = YES;
    gCustomIcon = icon;
}

// 文件被备份恢复替换或删除后，丢掉内存里的旧图，下次取图重新读盘。
static void DKPlusIconReload(void) {
    gCustomIconLoaded = NO;
    gCustomIcon = nil;
    DKTabBarAppearanceRefresh();
}

static NSString *DKPlusIconDetail(void) {
    return DKPlusIconCustom() ? @"已自定义" : @"抖音默认";
}

// 清除图片时同步重置自定义拍摄样式；该联动仅属弹窗交互，不放入 onChange 以免影响备份恢复。
static void DKPlusIconDidChange(AWESettingItemModel *item) {
    DKTabBarAppearanceRefresh();
    if (item) item.detail = DKPlusIconDetail();
    DKSettingsReloadCurrentPage();
}

static void DKPlusIconApply(UIImage *icon, AWESettingItemModel *item) {
    DKPlusIconStore(icon);
    if (!icon && DKPrefInteger(DKKeyPlusStyle) == DKPlusStyleCustom) {
        [NSUserDefaults.standardUserDefaults setInteger:DKPlusStyleDefault forKey:DKKeyPlusStyle];
    }
    DKPlusIconDidChange(item);
}

#pragma mark - 裁剪

static void DKPlusIconPresentCropper(UIViewController *presenter, UIImage *image, void (^completion)(BOOL picked)) {
    if (!presenter || !image) {
        if (completion) completion(NO);
        return;
    }
    DKIconCropper *cropper = [[DKIconCropper alloc] initWithImage:image completion:^(UIImage *cropped) {
        BOOL stored = NO;
        if (cropped) {
            DKPlusIconStore(cropped);
            stored = DKPlusIconCustom() == cropped;
        }
        if (completion) completion(stored);
    }];
    if (cropper) [presenter presentViewController:cropper animated:YES completion:nil];
    else if (completion) completion(NO);
}

#pragma mark - 相册

@interface DKPlusIconPickerRelay : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, copy) void (^completion)(BOOL picked);
@end

@implementation DKPlusIconPickerRelay

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    // 仅弱捕获 presenter，避免异步回调时挂在 picker 上的 relay 已释放。
    __weak UIViewController *presenter = self.presenter;
    void (^completion)(BOOL) = self.completion;

    // 裁剪页要等相册收完再开：present 不能压在别人的 dismiss 动画上。
    [picker dismissViewControllerAnimated:YES completion:^{
        if (![provider canLoadObjectOfClass:UIImage.class]) {
            if (completion) completion(NO);
            return;
        }
        [provider loadObjectOfClass:UIImage.class
                  completionHandler:^(UIImage *image, __unused NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![image isKindOfClass:UIImage.class]) {
                    if (completion) completion(NO);
                    return;
                }
                DKPlusIconPresentCropper(presenter, image, completion);
            });
        }];
    }];
}

@end

// 不建 PHPhotoLibrary，走进程外选取：不申请相册权限，也就不弹权限请求。
void DKPlusIconPick(UIViewController *presenter, void (^completion)(BOOL picked)) {
    if (!presenter) {
        if (completion) completion(NO);
        return;
    }

    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.imagesFilter;
    configuration.selectionLimit = 1;

    PHPickerViewController *picker =
        [[PHPickerViewController alloc] initWithConfiguration:configuration];
    DKPlusIconPickerRelay *relay = [[DKPlusIconPickerRelay alloc] init];
    relay.presenter = presenter;
    relay.completion = completion;
    picker.delegate = relay;
    // delegate 是弱引用，relay 得跟着 picker 一起活着。
    objc_setAssociatedObject(picker, &kDKPickerRelayKey, relay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [presenter presentViewController:picker animated:YES completion:nil];
}

#pragma mark - 弹窗

// 使用 Auto Layout 居中，避免 alert 收窄视图宽度时 autoresizing 产生偏移。
static UIViewController *DKPlusIconPreviewBox(UIImage *icon) {
    UIViewController *box = [[UIViewController alloc] init];
    box.preferredContentSize = CGSizeMake(kDKPreviewWidth, kDKPreviewSide + kDKPreviewPadding * 2.0);

    UIView *content = nil;
    if (icon) {
        UIImageView *thumbnail = [[UIImageView alloc] initWithImage:icon];
        thumbnail.contentMode = UIViewContentModeScaleAspectFit;
        content = thumbnail;
    } else {
        UILabel *label = [[UILabel alloc] init];
        label.text = @"选择图标";
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont systemFontOfSize:15.0];
        label.textColor = UIColor.secondaryLabelColor;
        content = label;
    }

    content.translatesAutoresizingMaskIntoConstraints = NO;
    [box.view addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.centerXAnchor constraintEqualToAnchor:box.view.centerXAnchor],
        [content.topAnchor constraintEqualToAnchor:box.view.topAnchor constant:kDKPreviewPadding],
        [content.widthAnchor constraintEqualToConstant:kDKPreviewSide],
        [content.heightAnchor constraintEqualToConstant:kDKPreviewSide]
    ]];
    return box;
}

static void DKPlusIconShowDialog(AWESettingItemModel *item, UIViewController *presenter) {
    UIImage *icon = DKPlusIconCustom();
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"更换拍摄图标"
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert setValue:DKPlusIconPreviewBox(icon) forKey:@"contentViewController"];

    __weak AWESettingItemModel *weakItem = item;
    __weak UIViewController *weakPresenter = presenter;

    UIAlertAction *clear = [UIAlertAction actionWithTitle:@"清除"
                                                    style:UIAlertActionStyleDestructive
                                                  handler:^(__unused UIAlertAction *action) {
        DKPlusIconApply(nil, weakItem);
    }];
    clear.enabled = icon != nil;
    [alert addAction:clear];

    [alert addAction:[UIAlertAction actionWithTitle:@"选择"
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        // 退一拍再开相册：直接 present 会压在 alert 自己的消失动画上。
        dispatch_async(dispatch_get_main_queue(), ^{
            DKPlusIconPick(weakPresenter, ^(BOOL picked) {
                if (picked) DKPlusIconDidChange(weakItem);
            });
        });
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 设置项注册

%ctor {
    DKSettingsRegister(DKKeyPlusIcon, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyPlusIcon, @"更换拍摄图标", DKPlusIconDetail(),
                                                 ^(AWESettingItemModel *it, UIViewController *presenter) {
            DKPlusIconShowDialog(it, presenter);
        });
        DKSettingsValue *icon = [DKSettingsValue imageWithName:DKKeyPlusIcon path:DKPlusIconPath() types:@[ @"public.png" ]
                                                      maxBytes:kDKPlusIconMaxBytes minSide:kDKPlusIconMinSide
                                                       maxSide:kDKPlusIconMaxSide square:YES];
        DKSettingsWithValues(item, @[ icon ], ^NSString *(NSArray *values, __unused BOOL brief) {
            return values[0] == NSNull.null ? @"抖音默认" : @"已自定义";
        });
        DKSettingsOnChange(item, ^{ DKPlusIconReload(); });
        return DKSettingsWithInfo(item,
            @"从相册选一张图片裁成圆形，作为拍摄按钮的图标；需在「拍摄按钮」中选择「自定义图片」。"
            @"悬浮玻璃底栏与抖音原生底栏都生效；点「清除」删除图片并把「拍摄按钮」改回默认。");
    });
}
