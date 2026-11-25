// DKFriendRecommendCardFilter.xm — 移除朋友页内容流「看看朋友推荐的作品」卡片（type 8 且 aweme 带 friendRecommendCard）。
// 在响应与预加载模型的 cardList 中过滤并返回新可变数组，从下次加载起生效。

#import "DouyinHeaders.h"
#import "DKFriendClean.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import <stdatomic.h>

static const NSInteger kDKFriendRecommendCardType = 8;
static atomic_uint_fast64_t gDKRemovedRecommendCards;

static BOOL DKIsFriendRecommendCard(id card) {
    if (![card isKindOfClass:%c(AWEConcernCardModel)] || ![card respondsToSelector:@selector(type)]) return NO;
    if ([(AWEConcernCardModel *)card type] != kDKFriendRecommendCardType) return NO;
    AWEAwemeModel *aweme = [card respondsToSelector:@selector(aweme)] ? [(AWEConcernCardModel *)card aweme] : nil;
    return [aweme respondsToSelector:@selector(friendRecommendCard)] && [aweme friendRecommendCard] != nil;
}

static NSArray *DKFilterCardList(NSArray *list) {
    if (!DKPrefBool(DKKeyFriendRemoveRecommendCard) || ![list isKindOfClass:NSArray.class] || list.count == 0) return list;

    NSIndexSet *drop = [list indexesOfObjectsPassingTest:^BOOL(id card, __unused NSUInteger index, __unused BOOL *stop) {
        return DKIsFriendRecommendCard(card);
    }];
    NSArray *result = list;
    if (drop.count) {
        NSMutableArray *filtered = [list mutableCopy];
        [filtered removeObjectsAtIndexes:drop];
        result = filtered;
        atomic_fetch_add(&gDKRemovedRecommendCards, drop.count);
    }
    return result;
}

NSString *DKFriendRecommendCardStatus(void) {
    return [NSString stringWithFormat:@"移除看看朋友推荐的作品=%d 累计过滤条目（含重复读取）=%llu\n", DKPrefBool(DKKeyFriendRemoveRecommendCard),
        (unsigned long long)atomic_load(&gDKRemovedRecommendCards)];
}

%hook AWEFamiliarFeedResponseModel

- (NSArray *)cardList {
    return DKFilterCardList(%orig);
}

%end

%hook AWEFamiliarFeedPreloadResponse

- (NSArray *)cardList {
    return DKFilterCardList(%orig);
}

%end
