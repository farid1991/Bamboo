#import <UIKit/UIKit.h>
#import "CBZArchive.h"

// One page: a zoomable scroll view that decodes its image off the main thread.
@interface ComicPageViewController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, readonly) NSInteger pageIndex;
// Called on single tap with the horizontal tap position as a fraction (0..1) of the view width.
@property (nonatomic, copy) void (^onTap)(CGFloat fraction);
// YES while the page is zoomed in (so swipes should pan the image, not turn pages or exit).
@property (nonatomic, readonly) BOOL isZoomedIn;
- (instancetype)initWithArchive:(CBZArchive *)archive index:(NSInteger)index;
@end
