// DKLayoutVariant.h — 抖音 AB 布局样式登记：每种样式绑定宿主类，记录各宿主的识别结果供调试导出诊断。

#ifndef DKLayoutVariant_h
#define DKLayoutVariant_h

#import <Foundation/Foundation.h>

@interface DKLayoutVariant : NSObject
/// 样式的宿主类；当前抖音没有该类时为 nil，调用方据此不安装该样式。
@property (nonatomic, readonly) Class hostClass;
@end

#ifdef __cplusplus
extern "C" {
#endif

/// 登记功能 feature 的一种样式，诊断按登记顺序输出。宿主类不存在时同样登记，诊断里标为缺失。
DKLayoutVariant *DKLayoutVariantRegister(NSString *feature, NSString *name, NSString *hostClassName);

/// 宿主按该样式读出了全部部件。主线程调用。
void DKLayoutVariantRecognized(DKLayoutVariant *variant, id host);

/// 宿主属于该样式但部件读不全，reason 写明读到了什么。主线程调用。
void DKLayoutVariantUnrecognized(DKLayoutVariant *variant, id host, NSString *reason);

/// 全部样式的诊断：宿主类是否存在、存活宿主中识别与未识别的数量、未识别原因。主线程调用。
NSString *DKLayoutVariantStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKLayoutVariant_h */
