// DKSettingsListCard.xm — 可排序列表的卡片形状：按行位置或拖动排布成形，分离与合拢之间路径形变。

#import "DKSettingsListInternal.h"
#import <objc/runtime.h>

static char kDKCardMaskKey;    // 卡片容器 → 列表卡片的形状遮罩
static char kDKCardShapeKey;   // 卡片容器 → 遮罩的目标形状
static char kDKCardDragKey;    // 卡片容器 → 目标形状所属的拖动轮次（为空表示静态形状）

static const CGFloat kDKCardCornerRadius = 10.0;
// 卡片分离处每侧内收的距离，两张分离的卡片之间留出两倍间距。
static const CGFloat kDKCardSplitInset = 2.0;
static const NSTimeInterval kDKCardMorphDuration = 0.3;
static NSString *const kDKCardMorphKey = @"dk.cardMorph";

// 卡片圆角随行在分区中的位置而定：0 无、1 上、2 下、3 四角。
static unsigned long long DKListCornerType(NSInteger row, NSUInteger rowCount) {
    return rowCount <= 1 ? 3 : row == 0 ? 1 : row == (NSInteger)rowCount - 1 ? 2 : 0;
}

#pragma mark - 卡片形状

// 卡片上下边各自的形态：与相邻卡片相连为直角，分区首尾为圆角，与相邻卡片分离时为圆角并内收。
typedef NS_ENUM(NSInteger, DKCardEdge) {
    DKCardEdgeJoined,
    DKCardEdgeOuter,
    DKCardEdgeSplit,
};

typedef struct {
    CGFloat topRadius;
    CGFloat bottomRadius;
    CGFloat topInset;
    CGFloat bottomInset;
} DKCardShape;

static DKCardShape DKCardShapeMake(DKCardEdge top, DKCardEdge bottom) {
    return (DKCardShape){
        top == DKCardEdgeJoined ? 0.0 : kDKCardCornerRadius,
        bottom == DKCardEdgeJoined ? 0.0 : kDKCardCornerRadius,
        top == DKCardEdgeSplit ? kDKCardSplitInset : 0.0,
        bottom == DKCardEdgeSplit ? kDKCardSplitInset : 0.0,
    };
}

static DKCardShape DKCardShapeForCorner(unsigned long long corner) {
    BOOL top = corner == 1 || corner == 3, bottom = corner == 2 || corner == 3;
    return DKCardShapeMake(top ? DKCardEdgeOuter : DKCardEdgeJoined, bottom ? DKCardEdgeOuter : DKCardEdgeJoined);
}

// 被拖动的卡片独立成形：分区首尾一侧保持外圆角，其余一侧与相邻卡片分离。
static DKCardShape DKCardIsolatedShape(NSInteger row, NSInteger rowCount) {
    return DKCardShapeMake(row <= 0 ? DKCardEdgeOuter : DKCardEdgeSplit,
                           row >= rowCount - 1 ? DKCardEdgeOuter : DKCardEdgeSplit);
}

// 四角各为一段三次曲线，半径为 0 时退化为点：任意两种形状的路径元素一一对应，可逐点插值形变。
static CGPathRef DKCardPathCreate(CGRect bounds, DKCardShape shape) {
    CGRect rect = bounds;
    rect.origin.y += shape.topInset;
    rect.size.height = MAX(rect.size.height - shape.topInset - shape.bottomInset, 0.0);
    CGFloat limit = MIN(CGRectGetWidth(rect), CGRectGetHeight(rect)) / 2.0;
    CGFloat top = MIN(shape.topRadius, limit), bottom = MIN(shape.bottomRadius, limit);
    CGFloat minX = CGRectGetMinX(rect), maxX = CGRectGetMaxX(rect);
    CGFloat minY = CGRectGetMinY(rect), maxY = CGRectGetMaxY(rect);
    // 控制点到圆弧端点的距离与半径之比，三次曲线以此逼近四分之一圆。
    static const CGFloat kHandle = 1.0 - 0.5523;
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, minX + top, minY);
    CGPathAddLineToPoint(path, NULL, maxX - top, minY);
    CGPathAddCurveToPoint(path, NULL, maxX - top * kHandle, minY, maxX, minY + top * kHandle, maxX, minY + top);
    CGPathAddLineToPoint(path, NULL, maxX, maxY - bottom);
    CGPathAddCurveToPoint(path, NULL, maxX, maxY - bottom * kHandle, maxX - bottom * kHandle, maxY, maxX - bottom, maxY);
    CGPathAddLineToPoint(path, NULL, minX + bottom, maxY);
    CGPathAddCurveToPoint(path, NULL, minX + bottom * kHandle, maxY, minX, maxY - bottom * kHandle, minX, maxY - bottom);
    CGPathAddLineToPoint(path, NULL, minX, minY + top);
    CGPathAddCurveToPoint(path, NULL, minX, minY + top * kHandle, minX + top * kHandle, minY, minX + top, minY);
    CGPathCloseSubpath(path);
    return path;
}

// 卡片容器换上自有遮罩并画到目标形状；需要动画时从当前显示的形状形变过去。
static void DKCardRender(UIView *card, BOOL animated) {
    CAShapeLayer *mask = card ? objc_getAssociatedObject(card, &kDKCardMaskKey) : nil;
    NSValue *value = mask ? objc_getAssociatedObject(card, &kDKCardShapeKey) : nil;
    if (!value) return;
    DKCardShape shape;
    [value getValue:&shape size:sizeof(shape)];
    CGRect bounds = card.bounds;
    CGPathRef path = DKCardPathCreate(bounds, shape);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (card.layer.mask != mask) card.layer.mask = mask;
    if (!CGRectEqualToRect(mask.frame, bounds)) mask.frame = bounds;
    if (animated && card.window) {
        CGPathRef from = ((CAShapeLayer *)mask.presentationLayer).path ?: mask.path;
        if (from && !CGPathEqualToPath(from, path)) {
            CABasicAnimation *morph = [CABasicAnimation animationWithKeyPath:@"path"];
            morph.fromValue = (__bridge id)from;
            morph.toValue = (__bridge id)path;
            morph.duration = kDKCardMorphDuration;
            morph.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [mask addAnimation:morph forKey:kDKCardMorphKey];
        }
    }
    if (!mask.path || !CGPathEqualToPath(mask.path, path)) mask.path = path;
    [CATransaction commit];
    CGPathRelease(path);
}

static void DKCardSetShape(AWESettingsTableViewCell *cell, DKCardShape shape, BOOL drag, BOOL animated) {
    UIView *card = [cell respondsToSelector:@selector(containerView)] ? cell.containerView : nil;
    if (!card) return;
    CAShapeLayer *mask = objc_getAssociatedObject(card, &kDKCardMaskKey);
    if (!mask) {
        mask = [CAShapeLayer layer];
        objc_setAssociatedObject(card, &kDKCardMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSValue *old = objc_getAssociatedObject(card, &kDKCardShapeKey);
    NSValue *value = [NSValue valueWithBytes:&shape objCType:@encode(DKCardShape)];
    objc_setAssociatedObject(card, &kDKCardShapeKey, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(card, &kDKCardDragKey, drag ? @(DKListDragGeneration()) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!animated && old && ![old isEqualToValue:value]) [mask removeAnimationForKey:kDKCardMorphKey];
    DKCardRender(card, animated);
}

// 卡片底部分割线随下边形态淡入淡出：只有与下一张卡片相连时显示。
static void DKCardSetLine(AWESettingsTableViewCell *cell, CGFloat alpha, BOOL animated) {
    UIView *line = [cell respondsToSelector:@selector(lineView)] ? cell.lineView : nil;
    if (!line || line.alpha == alpha) return;
    if (!animated || !line.window) {
        line.alpha = alpha;
        return;
    }
    [UIView animateWithDuration:kDKCardMorphDuration delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ line.alpha = alpha; } completion:nil];
}

// 行不再属于列表时交还宿主的圆角遮罩与分割线。
static void DKCardRelease(AWESettingsTableViewCell *cell) {
    UIView *card = [cell respondsToSelector:@selector(containerView)] ? cell.containerView : nil;
    CAShapeLayer *mask = card ? objc_getAssociatedObject(card, &kDKCardMaskKey) : nil;
    if (!mask) return;
    if (card.layer.mask == mask) card.layer.mask = nil;
    objc_setAssociatedObject(card, &kDKCardMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(card, &kDKCardShapeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(card, &kDKCardDragKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([cell respondsToSelector:@selector(lineView)]) cell.lineView.alpha = 1.0;
    [card setNeedsLayout];
}

static NSArray<AWESettingsTableViewCell *> *DKListSectionCards(UITableView *table, NSInteger section) {
    NSMutableArray<AWESettingsTableViewCell *> *cards = [NSMutableArray array];
    for (UITableViewCell *raw in table.visibleCells) {
        NSIndexPath *path = [table indexPathForCell:raw];
        if (!path || path.section != section || ![raw respondsToSelector:@selector(itemModel)]) continue;
        AWESettingsTableViewCell *cell = (AWESettingsTableViewCell *)raw;
        if (DKListCardItem(cell.itemModel)) [cards addObject:cell];
    }
    return cards;
}

// 静止时按行在分区中的位置成形。
static void DKListLayoutStatic(UITableView *table, NSInteger section, NSUInteger rowCount, BOOL animated) {
    for (AWESettingsTableViewCell *cell in DKListSectionCards(table, section)) {
        NSInteger row = [table indexPathForCell:cell].row;
        DKCardSetShape(cell, DKCardShapeForCorner(DKListCornerType(row, rowCount)), NO, animated);
        if ([cell respondsToSelector:@selector(lineView)]) cell.lineView.hidden = row >= (NSInteger)rowCount - 1;
        DKCardSetLine(cell, 1.0, animated);
    }
}

// 拖动中按卡片实际排布成形：被拖动的卡片独立成形；其余卡片按目标位置自上而下排列，
// 相邻两张之间出现空位（被拖动卡片的原位或落点）即在此分离，空位合拢即重新相连。
void DKListLayoutDrag(UITableView *table, NSInteger section) {
    static const CGFloat kTolerance = 0.5;
    NSInteger rowCount = section < table.numberOfSections ? [table numberOfRowsInSection:section] : 0;
    NSMutableArray<AWESettingsTableViewCell *> *cards = [NSMutableArray array];
    for (AWESettingsTableViewCell *cell in DKListSectionCards(table, section)) {
        if (cell.itemModel == DKListDragItem()) {
            DKCardSetShape(cell, DKCardIsolatedShape([table indexPathForCell:cell].row, rowCount), YES, NO);
            DKCardSetLine(cell, 0.0, NO);
            continue;
        }
        if (!cell.hidden && cell.alpha > 0.01) [cards addObject:cell];
    }
    [cards sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(CGRectGetMinY(a.frame)) compare:@(CGRectGetMinY(b.frame))];
    }];
    // 分区首尾以表头表尾为界，分区末行的下边始终是分区尾；首尾卡片外侧在可见范围内留空时同样视为分离。
    CGFloat sectionTop = CGRectGetMaxY([table rectForHeaderInSection:section]);
    CGFloat sectionBottom = CGRectGetMinY([table rectForFooterInSection:section]);
    CGFloat visibleTop = MAX(sectionTop, CGRectGetMinY(table.bounds));
    CGFloat visibleBottom = MIN(sectionBottom, CGRectGetMaxY(table.bounds));
    for (NSUInteger index = 0; index < cards.count; index++) {
        AWESettingsTableViewCell *cell = cards[index];
        CGFloat minY = CGRectGetMinY(cell.frame), maxY = CGRectGetMaxY(cell.frame);
        DKCardEdge top, bottom;
        if (index > 0) {
            top = minY - CGRectGetMaxY(cards[index - 1].frame) > kTolerance ? DKCardEdgeSplit : DKCardEdgeJoined;
        } else {
            top = minY - sectionTop <= kTolerance ? DKCardEdgeOuter
                : minY - visibleTop > kTolerance ? DKCardEdgeSplit : DKCardEdgeJoined;
        }
        if (index + 1 < cards.count) {
            bottom = CGRectGetMinY(cards[index + 1].frame) - maxY > kTolerance ? DKCardEdgeSplit : DKCardEdgeJoined;
        } else {
            BOOL last = [table indexPathForCell:cell].row >= rowCount - 1 || sectionBottom - maxY <= kTolerance;
            bottom = last ? DKCardEdgeOuter : visibleBottom - maxY > kTolerance ? DKCardEdgeSplit : DKCardEdgeJoined;
        }
        DKCardSetShape(cell, DKCardShapeMake(top, bottom), YES, YES);
        DKCardSetLine(cell, bottom == DKCardEdgeJoined ? 1.0 : 0.0, YES);
    }
}

// 行序或首尾变化后同步该分区可见行的宿主圆角类型；静止时卡片形变到新位置的形状，拖动中交给拖动排布。
void DKListSyncSectionCorners(UITableView *table, NSUInteger sectionIndex, NSUInteger rowCount) {
    if (!table || rowCount == 0) return;
    for (AWESettingsTableViewCell *cell in DKListSectionCards(table, (NSInteger)sectionIndex)) {
        unsigned long long corner = DKListCornerType([table indexPathForCell:cell].row, rowCount);
        if ([cell respondsToSelector:@selector(setCornerType:)] && cell.cornerType != corner) cell.cornerType = corner;
    }
    if (DKListDragging(table, (NSInteger)sectionIndex)) DKListScheduleDragPass();
    else DKListLayoutStatic(table, (NSInteger)sectionIndex, rowCount, YES);
}

// 预览的可见轮廓：所在行独立成形时的卡片形状，与拖动中该行卡片的遮罩一致。
UIBezierPath *DKListIsolatedPath(UITableView *tableView, NSIndexPath *indexPath, UITableViewCell *cell, UIView *card) {
    NSInteger rows = indexPath.section < tableView.numberOfSections ? [tableView numberOfRowsInSection:indexPath.section] : 0;
    CGPathRef path = DKCardPathCreate([card convertRect:card.bounds toView:cell], DKCardIsolatedShape(indexPath.row, rows));
    UIBezierPath *bezier = [UIBezierPath bezierPathWithCGPath:path];
    CGPathRelease(path);
    return bezier;
}

// 列表卡片的遮罩：拖动中保留本轮排布给出的形状，其余时候按宿主圆角类型成形。
void DKListLayoutCard(AWESettingsTableViewCell *cell, BOOL card) {
    UIView *container = [cell respondsToSelector:@selector(containerView)] ? cell.containerView : nil;
    if (!card || !container) {
        DKCardRelease(cell);
        return;
    }
    NSNumber *generation = objc_getAssociatedObject(container, &kDKCardDragKey);
    if (DKListDragActive() && generation.unsignedIntegerValue == DKListDragGeneration()) {
        DKCardRender(container, NO);
        return;
    }
    DKCardSetShape(cell, DKCardShapeForCorner(cell.cornerType), NO, NO);
    if (!DKListDragActive()) DKCardSetLine(cell, 1.0, NO);
}

%group DKListCardHooks
%hook AWESettingsTableViewCellContainer

// 抖音每次布局都按 cornerType 新建圆角遮罩；列表卡片换回自有遮罩，进行中的形变不受打断。
- (void)layoutSubviews {
    %orig;
    DKCardRender(self, NO);
}

%end
%end

%ctor {
    if (NSClassFromString(@"AWESettingsTableViewCellContainer")) { %init(DKListCardHooks); }
}
