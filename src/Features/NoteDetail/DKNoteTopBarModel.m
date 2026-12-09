// DKNoteTopBarModel.m — 顶栏部件的内容区域：图标取画出的像素，文字取对齐后的文字宽度。
#import "DKNoteTopBarModel.h"
#import "DKImageOpaque.h"

@interface DKNoteTopBarElement ()
@property (nonatomic, weak) UIView *view;
@property (nonatomic) CGRect content;
@end

static CGRect DKNoteTextContent(UIView *view) {
    CGRect bounds = view.bounds;
    if (![view isKindOfClass:UILabel.class]) return bounds;
    UILabel *label = (UILabel *)view;
    CGFloat width = MIN(CGRectGetWidth(bounds), [label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGRectGetHeight(bounds))].width);
    CGFloat x = CGRectGetMinX(bounds);
    if (label.textAlignment == NSTextAlignmentCenter) x += (CGRectGetWidth(bounds) - width) * 0.5;
    else if (label.textAlignment == NSTextAlignmentRight) x += CGRectGetWidth(bounds) - width;
    return CGRectMake(x, CGRectGetMinY(bounds), width, CGRectGetHeight(bounds));
}

@implementation DKNoteTopBarElement

+ (instancetype)elementWithView:(UIView *)view content:(CGRect)content {
    if (!view) return nil;
    DKNoteTopBarElement *element = [self new];
    element.view = view;
    element.content = content;
    return element;
}

+ (instancetype)elementWithView:(UIView *)view {
    return [self elementWithView:view content:view.bounds];
}

+ (instancetype)iconWithView:(UIView *)view {
    CGRect visible = DKViewOpaqueVisibleRect(view);
    return [self elementWithView:view content:CGRectIsNull(visible) ? view.bounds : visible];
}

+ (instancetype)textWithView:(UIView *)view {
    return [self elementWithView:view content:DKNoteTextContent(view)];
}

+ (instancetype)elementWithView:(UIView *)view text:(UIView *)text {
    if (!text) return nil;
    return [self elementWithView:view content:[text convertRect:DKNoteTextContent(text) toView:view]];
}

@end

@implementation DKNoteTopBarParts
@end
