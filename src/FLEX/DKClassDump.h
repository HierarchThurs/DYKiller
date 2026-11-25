// DKClassDump.h — 基于 ObjC 运行时元数据生成类头文件文本（内置安全内省检查）。

#ifndef DKClassDump_h
#define DKClassDump_h

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 该类是否可安全内省：不安全类黑名单，且无父类的仅 NSObject / NSProxy 通过。
BOOL DKClassIsSafe(Class cls);

/// 该类名是否为运行时生成的子类噪声（KVO / 崩溃修复 / 性能监控 / block / 含 % 的名字）。
BOOL DKClassNameIsRuntimeGenerated(NSString *name);

/// 生成单个类的头文件文本；内含安全内省检查与 @try 兜底，不安全 / nil 一律返回 nil。
NSString *DKClassDumpHeaderForClass(Class cls);

#ifdef __cplusplus
}
#endif

#endif /* DKClassDump_h */
