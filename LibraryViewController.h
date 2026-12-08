#import <UIKit/UIKit.h>

// Shows one folder of the library. rel == @"" is the top level.
@interface LibraryViewController : UIViewController
- (instancetype)initWithRelPath:(NSString *)rel;
@end
