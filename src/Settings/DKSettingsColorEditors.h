// DKSettingsColorEditors.h — 颜色编辑入口：系统选色器、十六进制输入页与渐变颜色页。

#import "DKSettings.h"

/// 以系统 UIColorPickerViewController 选色，关闭时回调；allowsAlpha 为 NO 时不提供不透明度。
void DKSettingsPresentSystemColorPicker(UIViewController *presenter, NSString *title, NSString *storedHex,
                                        BOOL allowsAlpha, void (^completion)(NSString *hex));

@interface DKColorTextController : UIViewController
- (instancetype)initWithTitle:(NSString *)title value:(NSString *)value sample:(DKColorSample *)sample
                   completion:(void (^)(NSString *value))completion;
@end

/// 渐变颜色设置子页面：预览、逐色系统选择器/十六进制、拖动排序、删除、添加、整条不透明度。
@interface DKGradientColorController : UIViewController
- (instancetype)initWithTitle:(NSString *)title value:(NSString *)gradient sample:(DKColorSample *)sample
                   completion:(void (^)(NSString *value))completion;
@end
