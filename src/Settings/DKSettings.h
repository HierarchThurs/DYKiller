// DKSettings.h — 设置菜单对外 API：登记、工厂、落盘值声明与子页构建。

#ifndef DKSettings_h
#define DKSettings_h

#import "DouyinHeaders.h"
#import "DKSettingsValue.h"

/// 每次建页时调用，返回一个新构建的设置项（以反映当前状态）。返回项的 identifier 应等于登记的键。
/// 备份工具也会调用它来收集值声明，所以 builder 只建项，不改全局状态。
typedef AWESettingItemModel *(^DKSettingItemBuilder)(void);

/// 颜色设置的预览样例，色板、十六进制输入页与渐变列表共用。alpha 在打开编辑页时求值，未给为 1；
/// alphaNote 由该不透明度给出说明文字（如「抖音原生不透明度 62%（只读）」），未给不显示。
@interface DKColorSample : NSObject
@property (nonatomic, copy) NSString *text;
/// 是否允许在颜色选择器里调不透明度：发布信息为 YES，弹幕为 NO（继承抖音原生）。
@property (nonatomic) BOOL alphaEditable;
@property (nonatomic, copy) CGFloat (^alpha)(void);
@property (nonatomic, copy) NSString *(^alphaNote)(CGFloat alpha);
@end

/// 设置页内的可排序列表：每个值一行，右侧拖动柄按住即可拖动排序，左滑点删除即删，松手或删除后立即写回。
/// 列表挂在一个已登记的项（锚点）上：建页时锚点之前逐值展开行，锚点以 addTitle 显示为「添加」行，之后接附加行。
/// 锚点保留登记时的标题、说明与值声明，搜索与备份按它识别整个列表；展开的行沿用锚点的前置与阻断关系。
@interface DKSettingsList : NSObject
/// read 返回当前值，write 写回整表。
+ (instancetype)listWithRead:(NSArray<NSString *> *(^)(void))read write:(void (^)(NSArray<NSString *> *values))write;
/// 按值建一行（图标、标题、点击）；identifier 与位置由列表动态维护，点击时经 indexOfRow: 取最新下标。
@property (nonatomic, copy) AWESettingItemModel *(^row)(NSString *value);
/// 锚点在页面上的标题，如「添加颜色」。
@property (nonatomic, copy) NSString *addTitle;
/// 值的个数上限，达到时「添加」行灰显；0 为不限。
@property (nonatomic) NSUInteger maximumCount;
/// 该值能否删除；未给时都能删。
@property (nonatomic, copy) BOOL (^removable)(NSString *value, NSArray<NSString *> *values);
/// 「添加」行之后的附加行；identifier 由调用方给定。
@property (nonatomic, copy) NSArray<AWESettingItemModel *> *(^trailing)(NSArray<NSString *> *values);
/// 新值插入的下标（0…values.count）；未给时追加到末尾。
@property (nonatomic, copy) NSUInteger (^insertionIndex)(NSString *value, NSArray<NSString *> *values);
@property (nonatomic, readonly) NSArray<NSString *> *values;
/// 返回逐值行在当前列表中的实时下标（拖动或删除后随之更新）；不属于本列表返回 NSNotFound。
- (NSUInteger)indexOfRow:(AWESettingItemModel *)row;
/// 按 insertionIndex 插入一项，原位插入一行并调用锚点 OnChange。
- (void)addValue:(NSString *)value;
/// 整表替换为 values：仍保留的值沿用原行并移到新位置，去掉的删行、新增的插行，调用锚点 OnChange。
- (void)setValues:(NSArray<NSString *> *)values;
/// 原位替换指定下标的值，刷新该行并调用锚点 OnChange。
- (void)replaceValueAtIndex:(NSUInteger)index withValue:(NSString *)value;
@end

// 实现分散在 .xm（ObjC++）与 .m（ObjC）两种编译单元里，需统一为 C 链接以正确链接。
#ifdef __cplusplus
extern "C" {
#endif

/// 按设置键登记一行。键未写进布局表时，这一行出现在一级页末尾的「未归类」分区。
void DKSettingsRegister(NSString *key, DKSettingItemBuilder builder);

/// 给设置项挂上 ⓘ 说明文案，返回 item 本身，便于直接写在 builder 的 return 里。
AWESettingItemModel *DKSettingsWithInfo(AWESettingItemModel *item, NSString *info);

/// 声明项的落盘值。describe 把规范值转成恢复预览里的文案，可空（按值的种类给默认文案）。
AWESettingItemModel *DKSettingsWithValues(AWESettingItemModel *item, NSArray<DKSettingsValue *> *values,
                                          DKSettingsDescribe describe);

/// 值变化后的刷新：界面上改值写入后、恢复写入后都会调用，在主线程。
AWESettingItemModel *DKSettingsOnChange(AWESettingItemModel *item, dispatch_block_t onChange);

/// 不进备份的项：纯动作，或按设备临时开关的项（调试工具）。
AWESettingItemModel *DKSettingsWithoutBackup(AWESettingItemModel *item);

/// 改动后要重启抖音才完全生效：恢复结果里单独点名。
AWESettingItemModel *DKSettingsNeedsRestart(AWESettingItemModel *item);

/// 破坏性动作：标题与图标显示为红色。
AWESettingItemModel *DKSettingsMarkDestructive(AWESettingItemModel *item);

/// 更新项自身的可用态（builder 给的那一层），并按联动锁与玻璃锁重算、刷新这一行。
void DKSettingsSetItemEnabled(AWESettingItemModel *item, BOOL enabled);

/// 开关项（identifier 即 NSUserDefaults 键）。detail 作为 ⓘ 说明，行内不显示。
AWESettingItemModel *DKMakeSwitch(NSString *key, NSString *title, NSString *detail);

/// 打开前须确认的开关：用户打开时先交给 confirm，confirm 调用 commit 才写入并触发 onChange；
/// 不调用即保持关闭。关闭不经确认。
AWESettingItemModel *DKMakeSwitchConfirmingOn(NSString *key, NSString *title, NSString *detail,
                                              void (^confirm)(UIViewController *presenter, dispatch_block_t commit));

/// 单选项：点击弹底部列表，选中项的下标写进 NSUserDefaults（整数），options[0] 对应 0。
/// 当前选中项显示在行右侧。
AWESettingItemModel *DKMakeChoice(NSString *key, NSString *title, NSArray<NSString *> *options);

/// 单选项：同 DKMakeChoice，未写入过时按 defaultIndex 显示；功能读取时须按同一默认处理未写入。
AWESettingItemModel *DKMakeChoiceWithDefault(NSString *key, NSString *title, NSArray<NSString *> *options, NSInteger defaultIndex);

/// 单选项：选中某项后先交给 confirm，confirm 调用 commit 才写入、刷新并触发 onChange；不调用即保持原值。
/// commit 可以异步调用（如先选图，成功后再提交），与页面是否还在无关。
AWESettingItemModel *DKMakeChoiceConfirm(NSString *key, NSString *title, NSArray<NSString *> *options,
                                         void (^confirm)(NSInteger index, UIViewController *presenter, dispatch_block_t commit));

/// 单行文字：点击弹输入框（取消 / 恢复默认 / 保存），行右侧显示当前文字或「默认」。
/// placeholder 是留空时显示的默认文字；maxWidth 按 DKSettingsTextWidth 计。值自动声明为 String，空串即未设置。
AWESettingItemModel *DKMakeTextInput(NSString *key, NSString *title, NSString *placeholder, NSUInteger maxWidth);

/// 同 DKMakeTextInput，另指定输入弹窗的说明 message、留空时行右侧显示的 emptyDetail 与清空按钮标题 resetTitle。
AWESettingItemModel *DKMakeTextInputWithPrompt(NSString *key, NSString *title, NSString *placeholder, NSUInteger maxWidth,
                                               NSString *message, NSString *emptyDetail, NSString *resetTitle);

/// 液态玻璃材质单选：关闭 / 模糊玻璃 / 清透玻璃。存成 key（开启）与 clearKey（清透）两个 BOOL，
/// 前置联动按 key 判定。onChange 在选定并写入后、以及恢复写入后调用，可空。
AWESettingItemModel *DKMakeGlassChoice(NSString *key, NSString *clearKey, NSString *title, void (^onChange)(void));

/// 点击后弹出 0–100 滑条。未写入过时显示 defaultPercent。onChange 在拖动写入时与恢复写入后调用，可空。
AWESettingItemModel *DKMakePercentSlider(NSString *key, NSString *title, NSString *message,
                                         NSInteger defaultPercent, void (^onChange)(NSInteger percent));

/// 点击后弹出有界数值滑条。值按 minimum–maximum 保存，详情与读数显示「值 + unit」（如 @" pt"）。
AWESettingItemModel *DKMakeUnitSlider(NSString *key, NSString *title, NSString *message,
                                      NSInteger minimum, NSInteger maximum, NSInteger defaultValue,
                                      NSString *unit, void (^onChange)(NSInteger value));

/// 点击后弹出有界百分比滑条。值按 minimum–maximum 保存，详情显示百分比；用于缩放等非 0–100 的范围。
AWESettingItemModel *DKMakeRangeSlider(NSString *key, NSString *title, NSString *message,
                                       NSInteger minimum, NSInteger maximum, NSInteger defaultValue,
                                       void (^onChange)(NSInteger value));

/// 缩放与位移类滑条：范围、默认值与单位取自 DKAdjustRange 登记表，随「扩展所有缩放与位移」放宽；
/// 说明末尾附当前可调范围。落盘值按扩展范围声明。key 必须已在登记表中。
AWESettingItemModel *DKMakeAdjustSlider(NSString *key, NSString *title, NSString *message,
                                        void (^onChange)(NSInteger value));

/// 同 DKMakeAdjustSlider，另在弹窗读数后附 note 给出的提示，随拖动刷新；返回 nil 时只显示数值。
AWESettingItemModel *DKMakeAdjustSliderWithNote(NSString *key, NSString *title, NSString *message,
                                                NSString *(^note)(NSInteger value),
                                                void (^onChange)(NSInteger value));

/// 动作项：点击时把该项与当前设置页交给 onTap，界面由功能自己弹。
/// 状态不落在 NSUserDefaults 上（key 只作 identifier）的功能用它；须声明值或排除备份。
AWESettingItemModel *DKMakeAction(NSString *key, NSString *title, NSString *detail,
                                  void (^onTap)(AWESettingItemModel *item, UIViewController *presenter));

/// 网页入口：点击用系统浏览器打开 url，不进备份。
AWESettingItemModel *DKMakeWebLink(NSString *key, NSString *title, NSString *url);

/// 固定颜色：点击打开系统 UIColorPickerViewController，存为 #AARRGGBB；sample.alphaEditable 控制是否提供透明度。
AWESettingItemModel *DKMakeColorPicker(NSString *key, NSString *title, DKColorSample *sample);

/// 固定颜色的十六进制入口：identifier 只作行标识，读写 colorKey 的存值，不进备份。
AWESettingItemModel *DKMakeColorHexInput(NSString *identifier, NSString *colorKey, NSString *title, DKColorSample *sample);

/// 把 anchor 变成 list 的锚点，返回 anchor。
AWESettingItemModel *DKSettingsWithList(AWESettingItemModel *anchor, DKSettingsList *list);

/// 渐变颜色：在所在分区逐色列出 2–8 个颜色（点行换色、拖动排序、左滑删除），末尾「添加颜色」；
/// sample.alphaEditable 为 YES 时再接一行「不透明度」，整条共用。保存为逗号分隔的 #AARRGGBB。
AWESettingItemModel *DKMakeColorGradientInput(NSString *key, NSString *title, DKColorSample *sample);

/// 重算当前设置页的联动灰显并刷新整页。改完某项的 detail 或写入取值后调用。
void DKSettingsReloadCurrentPage(void);

/// 建一个卡片分区；header、footer 可空。
AWESettingSectionModel *DKSettingsMakeSection(NSString *header, NSString *footer, NSArray<AWESettingItemModel *> *items);

/// 从 presenter 所在导航栈推入一个多分区子设置页，各项按 DKSettingsPrepareItem 收尾（保留项上已设的图标）。
/// sections 为空时不推入；返回上一页时，上一页重新接管弹窗并刷新。
void DKSettingsPushSections(UIViewController *presenter, NSString *title, NSArray<AWESettingSectionModel *> *sections);

/// 同 DKSettingsPushSections，另在第一个分区之上显示一段说明文字（抖音页脚样式，按页面宽度完整换行）；note 为空时不显示。
void DKSettingsPushNotedSections(UIViewController *presenter, NSString *title, NSString *note,
                                 NSArray<AWESettingSectionModel *> *sections);

/// 从 presenter 所在导航栈推入一个单分区子设置页，items 为空时不推入。
/// 返回上一页时，上一页重新接管弹窗并刷新。
void DKSettingsPushPage(UIViewController *presenter, NSString *title, NSString *sectionHeader,
                        NSArray<AWESettingItemModel *> *items);

/// 从 presenter 所在导航栈推入 DYKiller 设置一级页（推入时隐藏底栏）；presenter 不在导航栈里时不推入。
void DKSettingsOpenMain(UIViewController *presenter);

#ifdef __cplusplus
}
#endif

#endif /* DKSettings_h */
