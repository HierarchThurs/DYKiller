// DKElementRowHiding.h — 元素栈行（AWEBaseElementView）显隐的唯一属主，并保留宿主请求值以便复位。

#ifndef DKElementRowHiding_h
#define DKElementRowHiding_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 行是否应移除：播放页精简或右侧栏显示方式。
BOOL DKElementRowShouldRemove(UIView *row);

/// 按当前设置重写一次行的显隐。
void DKElementRowSync(UIView *row);

/// 抖音最近一次请求的行显隐；登记目录时区分原生隐藏与插件移除。
BOOL DKElementRowHostHidden(UIView *row);

#ifdef __cplusplus
}
#endif

#endif /* DKElementRowHiding_h */
