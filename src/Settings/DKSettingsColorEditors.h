// DKSettingsColorEditors.h — 颜色编辑入口：系统选色器与十六进制输入页。

#import "DKSettings.h"

/// 以系统 UIColorPickerViewController 选色，关闭时回调；allowsAlpha 为 NO 时不提供不透明度。
void DKSettingsPresentSystemColorPicker(UIViewController *presenter, NSString *title, NSString *storedHex,
                                        BOOL allowsAlpha, void (^completion)(NSString *hex));

@interface DKColorTextController : UIViewController
- (instancetype)initWithTitle:(NSString *)title value:(NSString *)value sample:(DKColorSample *)sample
                   completion:(void (^)(NSString *value))completion;
@end
