// DKSettingsListCell.m — 可排序列表的行外观：整行垫底色、代替箭头的拖动柄与自绘图标。

#import "DKSettingsListInternal.h"
#import <objc/runtime.h>

static char kDKHandleKey;      // cell → 拖动柄
static char kDKArrowHiddenKey; // cell 的箭头由拖动柄让位而隐藏（同时记录 detailLabel 平移）
static char kDKCustomIconKey;  // cell → 列表行自绘图标覆盖层（绕开宿主数据绑定对 iconImageView 的清空）
static char kDKIconHiddenKey;  // cell 原生 iconImageView 由自定义图标让位而隐藏
static char kDKBackdropKey;    // cell → 被列表垫底色替换前的原底色（NSNull 表示原为 nil）

static const CGFloat kDKHandleSide = 24.0;
// 拖动柄左右各放宽的可按区域。
static const CGFloat kDKHandleSlop = 14.0;

#pragma mark - 底色

// 自近而远叠合各层底色：遇到当前深浅色下不透明的一层即止，不足时以系统背景色垫底。
UIColor *DKListComposite(NSArray<UIColor *> *layers, UITraitCollection *traits) {
    NSMutableArray<UIColor *> *used = [NSMutableArray array];
    for (UIColor *layer in layers) {
        UIColor *color = [layer resolvedColorWithTraitCollection:traits];
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if (![color getRed:&r green:&g blue:&b alpha:&a] || a <= 0.001) continue;
        [used addObject:color];
        if (a >= 0.999) break;
    }
    CGFloat outR = 0, outG = 0, outB = 0, outA = 0;
    [[UIColor.systemBackgroundColor resolvedColorWithTraitCollection:traits] getRed:&outR green:&outG blue:&outB alpha:&outA];
    for (UIColor *color in [used reverseObjectEnumerator]) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        [color getRed:&r green:&g blue:&b alpha:&a];
        outR = r * a + outR * (1.0 - a);
        outG = g * a + outG * (1.0 - a);
        outB = b * a + outB * (1.0 - a);
    }
    return [UIColor colorWithRed:outR green:outG blue:outB alpha:1.0];
}

static NSArray<UIColor *> *DKListColorChain(UIView *view) {
    NSMutableArray<UIColor *> *layers = [NSMutableArray array];
    for (UIView *cursor = view; cursor; cursor = cursor.superview) {
        if (cursor.backgroundColor) [layers addObject:cursor.backgroundColor];
    }
    return layers;
}

// 抖音设置卡片是半透明动态色，页面底色在祖先视图上：卡片连同祖先底色合成为不透明色，供拖动预览使用。
UIColor *DKListOpaqueCardColor(UIView *card) {
    return DKListComposite(DKListColorChain(card), card.traitCollection);
}

// 列表行整行垫上页面底色：静止时与页面一致，增删与挪动时相互滑过的行按不透明层遮挡，半透明卡片不叠加发亮，卡片分离处露出页面底色。
static void DKListApplyBackdrop(UITableViewCell *cell, BOOL listRow) {
    id original = objc_getAssociatedObject(cell, &kDKBackdropKey);
    if (!listRow) {
        if (!original) return;
        cell.backgroundColor = original == NSNull.null ? nil : original;
        objc_setAssociatedObject(cell, &kDKBackdropKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    // 绑定数据时行可能尚未入窗；布局与主题刷新时按实际父链解析，供图层直接绘制。
    if (!cell.window) return;
    UIColor *backdrop = DKListComposite(DKListColorChain(cell.superview), cell.traitCollection);
    if ([cell.backgroundColor isEqual:backdrop]) return;
    if (!original) objc_setAssociatedObject(cell, &kDKBackdropKey, cell.backgroundColor ?: NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    cell.backgroundColor = backdrop;
}

// 拖动柄及其左右放宽的可按区域。
BOOL DKListPointOnHandle(UITableViewCell *cell, CGPoint point) {
    UIView *handle = cell ? objc_getAssociatedObject(cell, &kDKHandleKey) : nil;
    if (!handle || handle.hidden || !handle.superview) return NO;
    CGRect area = CGRectInset([handle convertRect:handle.bounds toView:cell], -kDKHandleSlop, 0.0);
    return point.x >= CGRectGetMinX(area) && point.x <= CGRectGetMaxX(area);
}

#pragma mark - 拖动柄与自绘图标

static void DKSettingsListLayoutCustomIcon(AWESettingsTableViewCell *cell, AWESettingItemModel *item, BOOL listRow) {
    UIImageView *iconView = [cell respondsToSelector:@selector(iconImageView)] ? cell.iconImageView : nil;
    UIImageView *overlay = objc_getAssociatedObject(cell, &kDKCustomIconKey);
    UIImage *specific = listRow && [item respondsToSelector:@selector(specificIconImage)] ? item.specificIconImage : nil;
    if (!specific || !iconView.superview) {
        overlay.hidden = YES;
        overlay.image = nil;
        if ([objc_getAssociatedObject(cell, &kDKIconHiddenKey) boolValue]) {
            iconView.alpha = 1.0;
            objc_setAssociatedObject(cell, &kDKIconHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!overlay) {
        overlay = [[UIImageView alloc] init];
        overlay.contentMode = UIViewContentModeCenter;
        overlay.userInteractionEnabled = NO;
        objc_setAssociatedObject(cell, &kDKCustomIconKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = iconView.superview;
    if (overlay.superview != host) [host addSubview:overlay];
    overlay.image = specific;
    overlay.frame = iconView.frame;
    overlay.hidden = CGRectIsEmpty(iconView.frame);
    iconView.alpha = 0.0;
    objc_setAssociatedObject(cell, &kDKIconHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DKSettingsListLayoutCell(AWESettingsTableViewCell *cell) {
    AWESettingItemModel *item = [cell respondsToSelector:@selector(itemModel)] ? cell.itemModel : nil;
    UIImageView *arrow = [cell respondsToSelector:@selector(arrowImageView)] ? cell.arrowImageView : nil;
    UILabel *detail = [cell respondsToSelector:@selector(detailLabel)] ? cell.detailLabel : nil;
    UIImageView *handle = objc_getAssociatedObject(cell, &kDKHandleKey);
    BOOL listRow = DKSettingsIsOwnItem(item) && DKListIndex(item) && arrow.superview;
    DKListApplyBackdrop(cell, DKListCardItem(item));
    DKListLayoutCard(cell, DKListCardItem(item));
    DKSettingsListLayoutCustomIcon(cell, item, listRow);
    if (!listRow) {
        handle.hidden = YES;
        if ([objc_getAssociatedObject(cell, &kDKArrowHiddenKey) boolValue]) {
            arrow.alpha = 1.0;
            detail.transform = CGAffineTransformIdentity;
            objc_setAssociatedObject(cell, &kDKArrowHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (CGRectIsEmpty(arrow.frame)) {
        handle.hidden = YES;
        return;
    }
    if (!handle) {
        UIImageSymbolConfiguration *config =
            [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightMedium];
        handle = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal" withConfiguration:config]];
        handle.contentMode = UIViewContentModeCenter;
        handle.userInteractionEnabled = NO;
        handle.accessibilityLabel = @"拖动排序";
        objc_setAssociatedObject(cell, &kDKHandleKey, handle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = arrow.superview;
    if (handle.superview != host) [host addSubview:handle];
    handle.hidden = NO;
    if (![handle.tintColor isEqual:DKSettingsAccessoryTint()]) handle.tintColor = DKSettingsAccessoryTint();
    CGPoint center = arrow.center;
    CGFloat right = CGRectGetMaxX(arrow.frame);
    handle.frame = CGRectMake(right - kDKHandleSide, center.y - kDKHandleSide / 2.0, kDKHandleSide, kDKHandleSide);
    arrow.alpha = 0.0;
    // 拖动柄比箭头宽，按左缘差值平移详情文字，防止文字压住拖动柄。
    CGFloat shift = CGRectGetMinX(handle.frame) - CGRectGetMinX(arrow.frame);
    detail.transform = shift < 0.0 ? CGAffineTransformMakeTranslation(shift, 0.0) : CGAffineTransformIdentity;
    objc_setAssociatedObject(cell, &kDKArrowHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
