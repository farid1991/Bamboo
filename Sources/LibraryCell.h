#import <UIKit/UIKit.h>
#import "LibraryItem.h"

@interface LibraryCell : UICollectionViewCell
@property (nonatomic, copy) NSString *representedRel;
- (void)configureWithItem:(LibraryItem *)item list:(BOOL)list cover:(UIImage *)cover;
- (void)setCover:(UIImage *)image;
+ (CGFloat)gridHeightForWidth:(CGFloat)width;
@end
