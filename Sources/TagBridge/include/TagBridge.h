#pragma once
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
#ifdef __cplusplus
extern "C" {
#endif
/// Values are the first value for each key. Writing a patch retains untouched multivalue tags.
NSDictionary<NSString *, NSString *> * _Nullable LPReadTags(NSString *path);
NSData * _Nullable LPReadCover(NSString *path);
BOOL LPWriteTags(NSString *path, NSDictionary<NSString *, NSString *> *patch,
                 BOOL changeCover, NSData * _Nullable cover, NSString *mime);
#ifdef __cplusplus
}
#endif
NS_ASSUME_NONNULL_END
