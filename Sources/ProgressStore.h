#import <Foundation/Foundation.h>

// Keyed by the comic's path relative to the Comics folder.
@interface ProgressStore : NSObject
// Returns @{ @"page": NSNumber, @"total": NSNumber } or nil.
+ (NSDictionary *)infoForComic:(NSString *)relPath;
+ (void)saveComic:(NSString *)relPath page:(NSInteger)page total:(NSInteger)total;
+ (void)clearComic:(NSString *)relPath;
@end
