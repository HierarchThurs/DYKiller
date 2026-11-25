// DKCommentSurvey.xm — 移除评论列表的氛围评价卡片。

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <objc/runtime.h>

static NSString *const kDKCommentSurveySectionClass = @"AWECommentPanelListSwiftImpl.CommentSurveySectionController";

@interface DKCommentSurveySection : NSObject
- (NSInteger)numberOfItems;
@end

%group DKCommentSurveyHooks
// numberOfItems 定义在父类 AWEBaseListSectionController 上，挂到 Swift 子类时 %orig 转调父类实现。
%hook DKCommentSurveySection

- (NSInteger)numberOfItems {
    if (DKPrefBool(DKKeyRemoveCommentSurvey)) return 0;
    return %orig;
}

%end
%end

%ctor {
    DKSettingsRegister(DKKeyRemoveCommentSurvey, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyRemoveCommentSurvey, @"移除评论区氛围评价",
                            @"移除评论列表中「你对该视频下的评论氛围是否满意？」评价卡片，下方评论随之上移");
    });

    Class section = NSClassFromString(kDKCommentSurveySectionClass);
    if (section && class_getInstanceMethod(section, @selector(numberOfItems))) {
        %init(DKCommentSurveyHooks, DKCommentSurveySection = section);
    }
}
