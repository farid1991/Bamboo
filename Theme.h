#import <UIKit/UIKit.h>

extern NSString *const ThemeDidChangeNotification;

@interface Theme : NSObject
+ (BOOL)isDark;
+ (void)toggle;
+ (UIColor *)background;
+ (UIColor *)surface;
+ (UIColor *)separator;
+ (UIColor *)textColor;
+ (UIColor *)secondaryText;
+ (UIColor *)accent;
+ (void)styleNavigationBar:(UINavigationBar *)bar;
@end
