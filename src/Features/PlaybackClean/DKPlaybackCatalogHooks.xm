// DKPlaybackCatalogHooks.xm — 作品开始展示时同步类型目录，并重新应用底部栏目背景透明。
#import "DKPlaybackCatalog.h"
#import "DKRelatedBarBackground.h"
#import "DouyinHeaders.h"

%hook AWEPlayInteractionViewController
// 晚到的行由既有元素栈布局入口补登；滑回已构建的作品时元素只重写栏目底色、栈不重排，透明在此处补上。
- (void)setIsDisplaying:(BOOL)displaying {
    %orig;
    if (!displaying) return;
    DKPlaybackCatalogRecordController(self);
    DKRelatedBarBackgroundApplyStack(self.bottomContainerView);
}
%end
