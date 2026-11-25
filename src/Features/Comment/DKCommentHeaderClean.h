// DKCommentHeaderClean.h — 评论区顶部业务标签行与评论分页的状态查询接口。

#ifndef DKCommentHeaderClean_h
#define DKCommentHeaderClean_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 输出各项档位、Hook 安装、当前顶部状态与守门计数，供调试探针使用。
NSString *DKCommentHeaderStatus(void);

#ifdef __cplusplus
}
#endif

#endif /* DKCommentHeaderClean_h */
