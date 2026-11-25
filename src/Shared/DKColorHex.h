// DKColorHex.h — 十六进制颜色规范化与固定色 / 渐变方案串校验。

#ifndef DKColorHex_h
#define DKColorHex_h
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
/// 归一化为 #RRGGBB：三位补全、六位原样、八位丢掉 alpha；不合法返回 nil。
NSString *DKColorHexNormalize(id raw);
/// 归一化为 #AARRGGBB：三位补全、六位补 FF、八位原样保留；不合法返回 nil。
NSString *DKColorHexNormalizeAlpha(id raw);
/// 校验固定色（单色）或渐变（2–8 色）方案串，返回逗号分隔的规范值；reason 输出失败原因。
NSString *DKColorHexNormalizeScheme(id raw, BOOL gradient, NSString **reason);
/// 校验规则同 DKColorHexNormalizeScheme，但每个颜色都输出 #AARRGGBB。
NSString *DKColorHexNormalizeSchemeAlpha(id raw, BOOL gradient, NSString **reason);
#ifdef __cplusplus
}
#endif
#endif
