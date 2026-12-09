// DKLayoutVariant.m — AB 布局样式登记表与各宿主识别结果的统计。

#import "DKLayoutVariant.h"

#import <objc/runtime.h>

@interface DKLayoutVariant ()
@property (nonatomic, copy) NSString *feature;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *hostClassName;
@property (nonatomic) Class hostClass;
// 存活宿主 → 最近一次未识别原因；识别成功记为空串。
@property (nonatomic, strong) NSMapTable<id, NSString *> *results;
@end

@implementation DKLayoutVariant
@end

static NSMutableArray<DKLayoutVariant *> *gDKLayoutVariants;

DKLayoutVariant *DKLayoutVariantRegister(NSString *feature, NSString *name, NSString *hostClassName) {
    DKLayoutVariant *variant = [DKLayoutVariant new];
    variant.feature = feature;
    variant.name = name;
    variant.hostClassName = hostClassName;
    variant.hostClass = objc_getClass(hostClassName.UTF8String);
    variant.results = [NSMapTable weakToStrongObjectsMapTable];
    if (!gDKLayoutVariants) gDKLayoutVariants = [NSMutableArray array];
    [gDKLayoutVariants addObject:variant];
    return variant;
}

void DKLayoutVariantRecognized(DKLayoutVariant *variant, id host) {
    if (host) [variant.results setObject:@"" forKey:host];
}

void DKLayoutVariantUnrecognized(DKLayoutVariant *variant, id host, NSString *reason) {
    if (host) [variant.results setObject:reason.length ? reason : @"未说明" forKey:host];
}

static void DKLayoutVariantAppend(NSMutableString *out, DKLayoutVariant *variant) {
    if (!variant.hostClass) {
        [out appendFormat:@"  %@：%@ 缺失\n", variant.name, variant.hostClassName];
        return;
    }
    NSUInteger recognized = 0, unrecognized = 0;
    NSMutableOrderedSet<NSString *> *reasons = [NSMutableOrderedSet orderedSet];
    for (id host in variant.results.keyEnumerator.allObjects) {
        NSString *reason = [variant.results objectForKey:host];
        if (reason.length == 0) {
            recognized++;
        } else {
            unrecognized++;
            [reasons addObject:reason];
        }
    }
    [out appendFormat:@"  %@：%@ 存在，存活宿主识别 %lu、未识别 %lu\n", variant.name, variant.hostClassName,
                      (unsigned long)recognized, (unsigned long)unrecognized];
    for (NSString *reason in reasons) [out appendFormat:@"    未识别：%@\n", reason];
}

NSString *DKLayoutVariantStatus(void) {
    if (gDKLayoutVariants.count == 0) return @"（没有登记的样式）\n";
    NSMutableString *out = [NSMutableString string];
    NSMutableOrderedSet<NSString *> *features = [NSMutableOrderedSet orderedSet];
    for (DKLayoutVariant *variant in gDKLayoutVariants) [features addObject:variant.feature];
    for (NSString *feature in features) {
        [out appendFormat:@"%@\n", feature];
        for (DKLayoutVariant *variant in gDKLayoutVariants) {
            if ([variant.feature isEqualToString:feature]) DKLayoutVariantAppend(out, variant);
        }
    }
    return out;
}
