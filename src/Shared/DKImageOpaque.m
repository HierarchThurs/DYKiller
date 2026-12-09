// DKImageOpaque.m — 逐像素扫描 alpha 求非透明包围盒（结果缓存在图片或视图的关联对象上）。

#import "DKImageOpaque.h"
#import <objc/runtime.h>

static char kDKImageOpaqueKey;
static char kDKViewOpaqueKey;

@interface DKViewOpaqueCache : NSObject
@property (nonatomic) CGSize size;
@property (nonatomic) CGRect rect;
@end
@implementation DKViewOpaqueCache
@end

static CGRect DKImageScanOpaque(CGImageRef source) {
    size_t width = CGImageGetWidth(source);
    size_t height = CGImageGetHeight(source);
    if (width == 0 || height == 0) return CGRectNull;

    uint8_t *alpha = (uint8_t *)calloc(width * height, sizeof(uint8_t));
    if (!alpha) return CGRectNull;
    CGContextRef context = CGBitmapContextCreate(alpha, width, height, 8, width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    if (!context) {
        free(alpha);
        return CGRectNull;
    }
    CGContextDrawImage(context, CGRectMake(0.0, 0.0, width, height), source);
    CGContextRelease(context);

    size_t minX = width, minY = height, maxX = 0, maxY = 0;
    for (size_t y = 0; y < height; y++) {
        for (size_t x = 0; x < width; x++) {
            if (alpha[y * width + x] == 0) continue;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    free(alpha);
    if (minX > maxX || minY > maxY) return CGRectNull;
    return CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1);
}

CGRect DKImageOpaquePixelRect(UIImage *image) {
    CGImageRef source = image.CGImage;
    if (!source) return CGRectNull;
    NSValue *cached = objc_getAssociatedObject(image, &kDKImageOpaqueKey);
    if (cached) return cached.CGRectValue;
    CGRect rect = DKImageScanOpaque(source);
    objc_setAssociatedObject(image, &kDKImageOpaqueKey, [NSValue valueWithCGRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return rect;
}

CGRect DKImageOpaqueVisibleRect(UIImageView *icon) {
    UIImage *image = icon.image;
    if (!image || CGRectIsEmpty(icon.bounds)) return CGRectNull;
    CGRect pixels = DKImageOpaquePixelRect(image);
    if (CGRectIsNull(pixels)) return icon.bounds;
    CGFloat scaleX = CGRectGetWidth(icon.bounds) / (image.size.width * image.scale);
    CGFloat scaleY = CGRectGetHeight(icon.bounds) / (image.size.height * image.scale);
    return CGRectMake(CGRectGetMinX(pixels) * scaleX, CGRectGetMinY(pixels) * scaleY,
                      CGRectGetWidth(pixels) * scaleX, CGRectGetHeight(pixels) * scaleY);
}

CGRect DKViewOpaqueVisibleRect(UIView *view) {
    if ([view isKindOfClass:UIImageView.class]) return DKImageOpaqueVisibleRect((UIImageView *)view);
    CGRect bounds = view.bounds;
    if (CGRectIsEmpty(bounds)) return CGRectNull;
    DKViewOpaqueCache *cache = objc_getAssociatedObject(view, &kDKViewOpaqueKey);
    if (cache && CGSizeEqualToSize(cache.size, bounds.size)) return cache.rect;

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:format];
    UIImage *snapshot = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextTranslateCTM(context.CGContext, -CGRectGetMinX(bounds), -CGRectGetMinY(bounds));
        [view.layer renderInContext:context.CGContext];
    }];
    CGRect pixels = DKImageScanOpaque(snapshot.CGImage);
    if (CGRectIsNull(pixels)) return bounds;
    CGFloat scale = snapshot.scale;
    cache = [DKViewOpaqueCache new];
    cache.size = bounds.size;
    cache.rect = CGRectMake(CGRectGetMinX(bounds) + CGRectGetMinX(pixels) / scale,
                            CGRectGetMinY(bounds) + CGRectGetMinY(pixels) / scale,
                            CGRectGetWidth(pixels) / scale, CGRectGetHeight(pixels) / scale);
    objc_setAssociatedObject(view, &kDKViewOpaqueKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return cache.rect;
}
