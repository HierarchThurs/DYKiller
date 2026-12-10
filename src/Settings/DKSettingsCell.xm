// DKSettingsCell.xm — 设置行增强：标题末尾的 ⓘ 说明按钮、破坏性项的红色图标与列表行的拖动柄。

#import "DKSettingsInternal.h"
#import <objc/runtime.h>

static char kDKInfoButtonKey;
static char kDKRedIconKey;  // 原图 → 同形的模板图，由图标视图着系统红

static const CGFloat kDKInfoHitSide = 28.0;
// 热区比图标宽，左缘往回收，图标与标题文字间距约 4pt。
static const CGFloat kDKInfoLeading = -2.0;

@interface AWESettingsTableViewCell (DKInfo)
- (void)dk_infoTapped:(UIButton *)sender;
@end

static NSString *DKCellInfo(AWESettingsTableViewCell *cell) {
    AWESettingItemModel *item = [cell respondsToSelector:@selector(itemModel)] ? cell.itemModel : nil;
    return DKSettingsIsOwnItem(item) ? DKSettingsItemInfo(item) : nil;
}

// 只给有说明的行建按钮；复用到抖音自己的行时按钮留着但隐藏。
static UIButton *DKInfoButton(AWESettingsTableViewCell *cell, BOOL create) {
    UIButton *button = objc_getAssociatedObject(cell, &kDKInfoButtonKey);
    if (button || !create) return button;
    button = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightRegular];
    [button setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:config]
            forState:UIControlStateNormal];
    button.accessibilityLabel = @"说明";
    [button addTarget:cell action:@selector(dk_infoTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(cell, &kDKInfoButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return button;
}

static void DKInfoButtonLayout(AWESettingsTableViewCell *cell) {
    NSString *info = DKCellInfo(cell);
    UILabel *title = [cell respondsToSelector:@selector(titleLabel)] ? cell.titleLabel : nil;
    UIButton *button = DKInfoButton(cell, info && title);
    if (!button) return;

    BOOL visible = info && title.superview && !title.hidden && title.text.length;
    button.hidden = !visible;
    if (!visible) return;

    UIView *host = cell.contentView;
    if (button.superview != host) [host addSubview:button];
    else if (host.subviews.lastObject != button) [host bringSubviewToFront:button];

    CGRect titleRect = [title convertRect:title.bounds toView:host];
    CGSize fit = [title sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGRectGetHeight(titleRect))];
    CGFloat textWidth = MIN(ceil(fit.width), CGRectGetWidth(titleRect));
    if (![button.tintColor isEqual:DKSettingsAccessoryTint()]) button.tintColor = DKSettingsAccessoryTint();
    button.frame = CGRectMake(CGRectGetMinX(titleRect) + textWidth + kDKInfoLeading,
                              CGRectGetMidY(titleRect) - kDKInfoHitSide / 2.0,
                              kDKInfoHitSide, kDKInfoHitSide);
}

// 抖音在绑定与布局时写入标题色与图标：之后把标题设为系统红，图标换成同形的模板图并着系统红，深浅色随特征自动解析。
static void DKDestructiveIconLayout(AWESettingsTableViewCell *cell) {
    AWESettingItemModel *item = [cell respondsToSelector:@selector(itemModel)] ? cell.itemModel : nil;
    if (!DKSettingsIsOwnItem(item) || !DKSettingsItemIsDestructive(item)) return;
    UIColor *red = UIColor.systemRedColor;
    UILabel *title = [cell respondsToSelector:@selector(titleLabel)] ? cell.titleLabel : nil;
    if (title && ![title.textColor isEqual:red]) title.textColor = red;

    UIImageView *iconView = [cell respondsToSelector:@selector(iconImageView)] ? cell.iconImageView : nil;
    UIImage *icon = iconView.image;
    if (!icon) return;
    if (![iconView.tintColor isEqual:red]) iconView.tintColor = red;
    if (icon.renderingMode == UIImageRenderingModeAlwaysTemplate) return;
    Class dynamicClass = %c(AWEUIDynamicImage);
    UIImage *source = (dynamicClass && [icon isKindOfClass:dynamicClass] && [icon respondsToSelector:@selector(image)])
        ? ([(AWEUIDynamicImage *)icon image] ?: icon) : icon;
    UIImage *redIcon = objc_getAssociatedObject(source, &kDKRedIconKey);
    if (!redIcon) {
        redIcon = [source imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        objc_setAssociatedObject(source, &kDKRedIconKey, redIcon, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    iconView.image = redIcon;
}

UIColor *DKSettingsAccessoryTint(void) {
    static UIColor *tint;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tint = [UIColor.labelColor colorWithAlphaComponent:0.45]; });
    return tint;
}

void DKSettingsCellRefresh(AWESettingsTableViewCell *cell) {
    if (!cell) return;
    DKInfoButtonLayout(cell);
    DKDestructiveIconLayout(cell);
    DKSettingsListLayoutCell(cell);
}

%hook AWESettingsTableViewCell

// 抖音在 setItemModel: 与 layoutSubviews 内部经 updateSubviewsColor / updateSubviewsAfterLayout 取色、写入图标并完成最终布局，行增强在两者之后补上。
- (void)setItemModel:(id)model {
    %orig;
    DKSettingsCellRefresh(self);
}

- (void)layoutSubviews {
    %orig;
    DKSettingsCellRefresh(self);
}

%new
- (void)dk_infoTapped:(UIButton *)sender {
    NSString *info = DKCellInfo(self);
    if (!info) return;
    AWESettingItemModel *item = self.itemModel;
    NSString *reason = item.isEnable ? nil : DKSettingsLockReason(item);
    DKSettingsShowTip(sender, reason ? [NSString stringWithFormat:@"%@\n%@", info, reason] : info);
}

%end
