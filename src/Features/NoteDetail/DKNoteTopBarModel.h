// DKNoteTopBarModel.h — 图文详情页顶栏的语义模型：各布局样式读出的部件按角色归位，并带上中部当前态。
#pragma once

#import <UIKit/UIKit.h>

/// 顶栏中部当前显示的状态。
typedef NS_ENUM(NSInteger, DKNoteTopBarState) {
    DKNoteTopBarStateEmpty = 0,  // 中部没有可见内容（态切换的淡化间隙）
    DKNoteTopBarStateAuthor,     // 头像、昵称、关注
    DKNoteTopBarStateTitle,      // 居中标题
    DKNoteTopBarStateSegmented,  // 分页标签
};

/// 顶栏的一个部件：view 是玻璃槽位、点击目标与几何来源，content 是要与玻璃对齐的内容区域（view 坐标）。
/// content 在读取时按原生布局求出，不含本模块施加的平移。
@interface DKNoteTopBarElement : NSObject
@property (nonatomic, weak, readonly) UIView *view;
@property (nonatomic, readonly) CGRect content;
/// 随 view 一起平移的同级视图（部件内容由多个渲染视图拼成时）。
@property (nonatomic, copy) NSArray<UIView *> *companions;

/// 内容为整个视图。view 为 nil 时返回 nil，以下同。
+ (instancetype)elementWithView:(UIView *)view;
/// 图标：内容为实际画出的像素区域。
+ (instancetype)iconWithView:(UIView *)view;
/// 文字：UILabel 按对齐方式取文字所占宽度，其余视图为整个视图。
+ (instancetype)textWithView:(UIView *)view;
/// 容器里的文字：内容为 text 的文字区域换算到 view 坐标；text 为 nil 时返回 nil。
+ (instancetype)elementWithView:(UIView *)view text:(UIView *)text;
@end

/// 一次读出的顶栏部件。作者态与标题态部件不在当前态时也应读出：引擎预先把它们排到玻璃位，淡入时已在终点。
@interface DKNoteTopBarParts : NSObject
@property (nonatomic) DKNoteTopBarState state;
/// 返回键，必需；其垂直中心为整排玻璃的中线。
@property (nonatomic, strong) DKNoteTopBarElement *back;
@property (nonatomic, strong) DKNoteTopBarElement *search;
@property (nonatomic, strong) DKNoteTopBarElement *avatar;
@property (nonatomic, strong) DKNoteTopBarElement *name;
@property (nonatomic, strong) DKNoteTopBarElement *follow;
@property (nonatomic, strong) DKNoteTopBarElement *title;
/// 分页标签：view 为槽位与点击目标，content 为标签文字。
@property (nonatomic, copy) NSArray<DKNoteTopBarElement *> *segments;
/// 由玻璃取代而淡出的装饰：分隔线、分页指示条、原生胶囊底。
@property (nonatomic, copy) NSArray<UIView *> *decorations;
/// 正在退场、仍在视图树里的上一态部件：保持上一轮的平移与淡出，不复位。
@property (nonatomic, copy) NSArray<UIView *> *retained;
/// 顶栏未切到分段态但列表已吸顶（单分页）。
@property (nonatomic) BOOL listPinned;
@end
