// DKPublishRegion.h — 发布地区解析（仅 Foundation）：国内按区划表到地级，国外经 GeoNames 查城市 ID。

#ifndef DKPublishRegion_h
#define DKPublishRegion_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 区划表（DKPublishRegionTable.m）：省级 2 位、地级 4 位、省直辖县级 6 位代码 → 简称。
NSDictionary<NSString *, NSString *> *DKPublishRegionProvinces(void);
NSDictionary<NSString *, NSString *> *DKPublishRegionPrefectures(void);
NSDictionary<NSString *, NSString *> *DKPublishRegionCounties(void);

/// 国内 6 位区划代码 → 「省 市」；地级查不到时退到省级。不是已知省级前缀的 6 位数字返回 nil。
NSString *DKPublishRegionChinaName(NSString *code);

/// ISO 3166-1 alpha-2 国家地区码 → 中文名；港澳台为「中国香港」「中国澳门」「中国台湾」。未知返回 nil。
NSString *DKPublishRegionCountryName(NSString *region);

/// 作品的显示地区，主线程调用。国外地名 ID 未缓存且填了用户名时发起查询（同一 ID 同时只发一次，
/// 失败的 ID 隔 10 分钟或换用户名后再试），查到后在主线程调 resolved(地名 ID)；当前先返回可得的兜底地名。
NSString *DKPublishRegionName(NSString *cityCode, NSString *region, NSString *ipAttribution, NSString *username,
                              void (^resolved)(NSString *geonameId));

/// 诊断：进行中与失败的地名查询数量。
NSString *DKPublishRegionStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKPublishRegion_h */
