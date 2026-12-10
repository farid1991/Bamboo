#import <UIKit/UIKit.h>
#import "CBZArchive.h"

@interface ReaderViewController : UIViewController
// relPath is the comic's path relative to the Comics folder (used for progress and comic/manga type).
- (instancetype)initWithArchive:(CBZArchive *)archive relPath:(NSString *)relPath;
@end
