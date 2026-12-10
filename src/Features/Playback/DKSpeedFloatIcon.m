// DKSpeedFloatIcon.m — 倍速悬浮按钮图标：相册或文件导入，GIF 保留动画并缩小重编码，静态图转 PNG。

#import "DKSpeedFloatIcon.h"
#import "DKSpeedFloatButton.h"
#import "DKKeys.h"
#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static char kDKIconPickerRelayKey;
static BOOL gDKIconPickerBusy;

// 基准 48pt，扩展放大至 200% 为 96pt，3 倍屏对应 288 像素。
static const CGFloat kDKIconPixels = 288.0;
static const NSUInteger kDKIconMaxFrames = 150;
static const NSUInteger kDKIconMaxBytes = 4 * 1024 * 1024;
static const NSUInteger kDKIconSourceMaxBytes = 32 * 1024 * 1024;

static UIImage *gDKIcon;
static BOOL gDKIconLoaded;

static NSString *DKIconPath(void) {
    static NSString *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        NSString *directory = [support stringByAppendingPathComponent:@"DYKiller"];
        [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        path = [directory stringByAppendingPathComponent:@"speed-float-icon"];
    });
    return path;
}

DKSettingsValue *DKSpeedFloatIconValue(void) {
    return [DKSettingsValue imageWithName:DKKeySpeedFloatIcon path:DKIconPath()
                                    types:@[ @"public.png", @"com.compuserve.gif" ]
                                 maxBytes:kDKIconMaxBytes minSide:16 maxSide:512 square:NO];
}

static double DKIconFrameDelay(CGImageSourceRef source, size_t index) {
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
    NSDictionary *gif = properties[(__bridge NSString *)kCGImagePropertyGIFDictionary];
    NSNumber *delay = gif[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime];
    if (delay.doubleValue <= 0) delay = gif[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
    return delay.doubleValue >= 0.02 ? delay.doubleValue : 0.1;
}

static CGImageRef DKIconCreateFrame(CGImageSourceRef source, size_t index) {
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(kDKIconPixels),
    };
    return CGImageSourceCreateThumbnailAtIndex(source, index, (__bridge CFDictionaryRef)options);
}

static UIImage *DKIconDecode(NSData *data) {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    size_t count = CGImageSourceGetCount(source);
    UIImage *image = nil;
    if (count > 1) {
        // 动图按最短帧间隔把每帧重复若干次，近似保留不等长的帧时长。
        double unit = INFINITY, total = 0;
        for (size_t index = 0; index < count; index++) unit = MIN(unit, DKIconFrameDelay(source, index));
        NSMutableArray<UIImage *> *frames = [NSMutableArray array];
        for (size_t index = 0; index < count; index++) {
            CGImageRef frame = CGImageSourceCreateImageAtIndex(source, index, NULL);
            if (!frame) continue;
            UIImage *still = [UIImage imageWithCGImage:frame scale:UIScreen.mainScreen.scale orientation:UIImageOrientationUp];
            CGImageRelease(frame);
            double delay = DKIconFrameDelay(source, index);
            NSUInteger repeat = MAX((NSUInteger)1, (NSUInteger)lround(delay / unit));
            for (NSUInteger copy = 0; copy < repeat && frames.count < 600; copy++) [frames addObject:still];
            total += delay;
        }
        image = frames.count ? [UIImage animatedImageWithImages:frames duration:total] : nil;
    } else {
        image = [UIImage imageWithData:data scale:UIScreen.mainScreen.scale];
    }
    CFRelease(source);
    return image;
}

UIImage *DKSpeedFloatIconImage(void) {
    if (!gDKIconLoaded) {
        gDKIconLoaded = YES;
        gDKIcon = DKIconDecode([NSData dataWithContentsOfFile:DKIconPath()]);
    }
    return gDKIcon;
}

void DKSpeedFloatIconReload(void) {
    gDKIconLoaded = NO;
    gDKIcon = nil;
    DKSpeedFloatSync();
}

// 多帧 GIF 缩小后重编码为 GIF，其余图片取首帧缩小存为 PNG；不合规返回 nil 并给出原因。
static NSData *DKIconNormalize(NSData *data, NSString **reason) {
    CGImageSourceRef source = data.length ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) {
        if (reason) *reason = @"无法读取图片";
        return nil;
    }
    size_t count = CGImageSourceGetCount(source);
    BOOL animated = count > 1 && [(__bridge NSString *)CGImageSourceGetType(source) isEqualToString:UTTypeGIF.identifier];
    size_t frames = animated ? MIN(count, kDKIconMaxFrames) : 1;
    NSMutableData *output = [NSMutableData data];
    CFStringRef type = (__bridge CFStringRef)(animated ? UTTypeGIF.identifier : UTTypePNG.identifier);
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)output, type, frames, NULL);
    BOOL complete = destination != NULL;
    if (destination && animated) {
        NSDictionary *loop = @{ (__bridge NSString *)kCGImagePropertyGIFDictionary: @{ (__bridge NSString *)kCGImagePropertyGIFLoopCount: @0 } };
        CGImageDestinationSetProperties(destination, (__bridge CFDictionaryRef)loop);
    }
    for (size_t index = 0; complete && index < frames; index++) {
        CGImageRef frame = DKIconCreateFrame(source, index);
        if (!frame) { complete = NO; break; }
        NSDictionary *properties = animated ? @{ (__bridge NSString *)kCGImagePropertyGIFDictionary:
            @{ (__bridge NSString *)kCGImagePropertyGIFDelayTime: @(DKIconFrameDelay(source, index)) } } : nil;
        CGImageDestinationAddImage(destination, frame, (__bridge CFDictionaryRef)properties);
        CGImageRelease(frame);
    }
    complete = complete && CGImageDestinationFinalize(destination);
    if (destination) CFRelease(destination);
    CFRelease(source);
    if (!complete) {
        if (reason) *reason = @"无法转换图片";
        return nil;
    }
    return [DKSpeedFloatIconValue() normalize:output reason:reason];
}

static BOOL DKIconStore(NSData *data, NSString **reason) {
    NSString *path = DKIconPath();
    if (!data) {
        NSError *error = nil;
        if ([NSFileManager.defaultManager fileExistsAtPath:path] && ![NSFileManager.defaultManager removeItemAtPath:path error:&error]) {
            if (reason) *reason = @"无法删除图标文件";
            return NO;
        }
    } else if (![data writeToFile:path options:NSDataWritingAtomic error:NULL]
               || ![[NSData dataWithContentsOfFile:path] isEqualToData:data]) {
        if (reason) *reason = @"无法保存图标文件";
        return NO;
    }
    DKSpeedFloatIconReload();
    return YES;
}

#pragma mark - 选图

static void DKIconShowError(UIViewController *presenter, NSString *message) {
    if (!presenter.view.window) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法设置图标" message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@interface DKSpeedFloatIconRelay : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, copy) dispatch_block_t didChange;
@end

@implementation DKSpeedFloatIconRelay

- (void)importURL:(NSURL *)url {
    // 选择器给的 URL 只在回调期间有效，返回前把数据读进内存。
    BOOL access = [url startAccessingSecurityScopedResource];
    NSNumber *length = nil;
    [url getResourceValue:&length forKey:NSURLFileSizeKey error:NULL];
    NSData *data = url && length.unsignedLongLongValue <= kDKIconSourceMaxBytes
        ? [NSData dataWithContentsOfURL:url options:0 error:NULL] : nil;
    if (access) [url stopAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *reason = data ? nil : @"图片过大或无法读取";
        NSData *normalized = data ? DKIconNormalize(data, &reason) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *failure = reason;
            BOOL stored = normalized && DKIconStore(normalized, &failure);
            gDKIconPickerBusy = NO;
            if (!stored) {
                DKIconShowError(self.presenter, failure ?: @"无法读取图片");
                return;
            }
            if (self.didChange) self.didChange();
        });
    });
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) { gDKIconPickerBusy = NO; return; }
        // 先按 GIF 取原文件，保住动画；不是 GIF 再按通用图片取。
        NSString *type = [provider hasItemConformingToTypeIdentifier:UTTypeGIF.identifier] ? UTTypeGIF.identifier : UTTypeImage.identifier;
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, __unused NSError *error) {
            [self importURL:url];
        }];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    [controller dismissViewControllerAnimated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [self importURL:url]; });
    }];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    gDKIconPickerBusy = NO;
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    gDKIconPickerBusy = NO;
}

@end

static void DKIconPresentSource(UIViewController *presenter, BOOL album, dispatch_block_t didChange) {
    if (!presenter.view.window || presenter.presentedViewController || gDKIconPickerBusy) return;
    gDKIconPickerBusy = YES;
    DKSpeedFloatIconRelay *relay = [DKSpeedFloatIconRelay new];
    relay.presenter = presenter;
    relay.didChange = didChange;
    UIViewController *picker;
    if (album) {
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = PHPickerFilter.imagesFilter;
        configuration.selectionLimit = 1;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *photos = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        photos.delegate = relay;
        picker = photos;
    } else {
        UIDocumentPickerViewController *files = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[ UTTypeImage ] asCopy:YES];
        files.delegate = relay;
        picker = files;
    }
    objc_setAssociatedObject(picker, &kDKIconPickerRelayKey, relay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [presenter presentViewController:picker animated:YES completion:nil];
    picker.presentationController.delegate = relay;
}

static UIViewController *DKIconPreview(void) {
    UIViewController *box = [[UIViewController alloc] init];
    box.preferredContentSize = CGSizeMake(250.0, 96.0);
    UIImage *icon = DKSpeedFloatIconImage();
    UIView *preview;
    if (icon) {
        UIImageView *image = [[UIImageView alloc] initWithImage:icon];
        image.contentMode = UIViewContentModeScaleAspectFit;
        preview = image;
    } else {
        preview = DKSpeedFloatMakePreview(1.5);
    }
    UILabel *detail = [[UILabel alloc] init];
    detail.text = icon ? (icon.images.count > 1 ? @"当前：自定义动图" : @"当前：自定义图片") : @"当前：默认图标";
    detail.font = [UIFont systemFontOfSize:13.0];
    detail.textColor = UIColor.secondaryLabelColor;
    detail.textAlignment = NSTextAlignmentCenter;
    for (UIView *view in @[ preview, detail ]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [box.view addSubview:view];
    }
    [NSLayoutConstraint activateConstraints:@[
        [preview.centerXAnchor constraintEqualToAnchor:box.view.centerXAnchor],
        [preview.topAnchor constraintEqualToAnchor:box.view.topAnchor constant:6.0],
        [preview.widthAnchor constraintEqualToConstant:56.0],
        [preview.heightAnchor constraintEqualToConstant:56.0],
        [detail.topAnchor constraintEqualToAnchor:preview.bottomAnchor constant:8.0],
        [detail.centerXAnchor constraintEqualToAnchor:box.view.centerXAnchor],
    ]];
    return box;
}

void DKSpeedFloatIconShowPicker(UIViewController *presenter, dispatch_block_t didChange) {
    if (!presenter || gDKIconPickerBusy || presenter.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"悬浮按钮图标"
        message:@"支持静态图片与 GIF 动图，按悬浮按钮大小等比显示。" preferredStyle:UIAlertControllerStyleAlert];
    [alert setValue:DKIconPreview() forKey:@"contentViewController"];
    __weak UIAlertController *weakAlert = alert;
    for (NSNumber *album in @[ @YES, @NO ]) {
        [alert addAction:[UIAlertAction actionWithTitle:album.boolValue ? @"从相册选择" : @"从文件选择"
                                                  style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            // 等弹窗退出后再打开系统选择器。
            [weakAlert dismissViewControllerAnimated:YES completion:^{ DKIconPresentSource(presenter, album.boolValue, didChange); }];
        }]];
    }
    UIAlertAction *reset = [UIAlertAction actionWithTitle:@"恢复默认图标" style:UIAlertActionStyleDestructive
                                                  handler:^(__unused UIAlertAction *action) {
        NSString *reason = nil;
        if (!DKIconStore(nil, &reason)) {
            dispatch_async(dispatch_get_main_queue(), ^{ DKIconShowError(presenter, reason); });
            return;
        }
        if (didChange) didChange();
    }];
    reset.enabled = DKSpeedFloatIconImage() != nil;
    [alert addAction:reset];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
