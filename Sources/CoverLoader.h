#import <UIKit/UIKit.h>
#import "LibraryItem.h"

// Loads cover thumbnails (first page of a comic; first comic inside a folder) off the main thread,
// with a memory cache and a small on-disk cache in <Comics>/.covers.
@interface CoverLoader : NSObject
+ (UIImage *)cachedCoverForItem:(LibraryItem *)item;
+ (void)loadCoverForItem:(LibraryItem *)item completion:(void (^)(UIImage *image))completion;
@end
