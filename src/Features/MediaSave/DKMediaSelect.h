// DKMediaSelect.h — 选址规则（仅 Foundation）：从 DKMediaResolver 抽取的字典中选出无水印、相册可用的下载地址。
#ifndef DKMediaSelect_h
#define DKMediaSelect_h

#import "DKMediaSaveItem.h"

#ifdef __cplusplus
extern "C" {
#endif

// 输入字典约定：地址字典 urls:[NSString] key:URLKey w/h:NSNumber；
// 视频字典 bitrates:[{codec:is_h265, bitrate, gear, addr}] h264/play/cover:地址字典；
// 图集项字典 urls/free:[NSString] clipType/livePhotoType clip:视频字典；作品字典与评论字典按上述字段组合。

// 去空、去重，剔除带服务端水印参数的地址。
NSArray<NSString *> *DKSelectCleanURLs(NSArray *urls);
// URLKey 里的编码段：h264 / bytevc1 / bytevc2，识别不出返回 nil。
NSString *DKSelectCodecOfKey(NSString *key);

NSArray<DKMediaCandidate *> *DKSelectVideoCandidates(NSDictionary *video);
NSArray<DKMediaCandidate *> *DKSelectImageCandidates(NSArray *urls, NSArray *free);
NSArray<DKMediaCandidate *> *DKSelectPlainCandidates(NSArray *urls, NSString *tag);

BOOL DKSelectAwemeIsAlbum(NSDictionary *aweme);
NSUInteger DKSelectAlbumCurrentIndex(NSDictionary *aweme);
DKMediaSaveItem *DKSelectAlbumEntry(NSDictionary *entry);
NSArray<DKMediaSaveItem *> *DKSelectAlbumItems(NSDictionary *aweme, BOOL all);
// 非图集作品：视频，或视频形式的实况。
DKMediaSaveItem *DKSelectAwemeMain(NSDictionary *aweme);
DKMediaSaveItem *DKSelectAwemeCover(NSDictionary *aweme);
DKMediaSaveItem *DKSelectAwemeMusic(NSDictionary *aweme);

// index < 0 时返回评论里的全部图片、实况与视频。
NSArray<DKMediaSaveItem *> *DKSelectCommentItems(NSDictionary *comment, NSInteger index);
BOOL DKSelectCommentHasMedia(NSDictionary *comment);
DKMediaSaveItem *DKSelectCommentSticker(NSDictionary *comment);
// 表情：urlGroups 按优先级给出若干组地址。
DKMediaSaveItem *DKSelectStickerItem(NSArray<NSArray *> *urlGroups);

NSString *DKSelectMainTitle(NSDictionary *aweme);
NSString *DKSelectAlbumCurrentTitle(NSDictionary *aweme);
NSString *DKSelectAlbumAllTitle(NSDictionary *aweme);

#ifdef __cplusplus
}
#endif

#endif
