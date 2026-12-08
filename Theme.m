#import "Theme.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

NSString *const ThemeDidChangeNotification = @"ThemeDidChangeNotification";
static NSString *const kDarkKey = @"DarkMode";

#define RGB(r, g, b) [UIColor colorWithRed:(r) / 255.0 green:(g) / 255.0 blue:(b) / 255.0 alpha:1.0]

@implementation Theme

+ (BOOL)isDark {
	id v = [[NSUserDefaults standardUserDefaults] objectForKey:kDarkKey];
	return v ? [v boolValue] : YES; // dark by default
}

+ (void)toggle {
	[[NSUserDefaults standardUserDefaults] setBool:![self isDark] forKey:kDarkKey];
	[[NSUserDefaults standardUserDefaults] synchronize];
	[[NSNotificationCenter defaultCenter] postNotificationName:ThemeDidChangeNotification object:nil];
}

// Dark mode uses dark gray rather than black.
+ (UIColor *)background    { return [self isDark] ? RGB(38, 38, 42)    : RGB(244, 244, 247); }
+ (UIColor *)surface       { return [self isDark] ? RGB(50, 50, 55)    : RGB(255, 255, 255); }
+ (UIColor *)separator     { return [self isDark] ? RGB(74, 74, 80)    : RGB(214, 214, 220); }
+ (UIColor *)textColor     { return [self isDark] ? RGB(242, 242, 245) : RGB(28, 28, 30); }
+ (UIColor *)secondaryText { return [self isDark] ? RGB(160, 160, 168) : RGB(110, 110, 118); }
+ (UIColor *)accent        { return RGB(26, 141, 45); } // #1a8d2d, same in light and dark

+ (void)styleNavigationBar:(UINavigationBar *)bar {
	if (!bar) return;
	bar.barStyle = [self isDark] ? UIBarStyleBlack : UIBarStyleDefault;
	[[UIApplication sharedApplication] setStatusBarStyle:[self isDark] ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault];
	bar.barTintColor = [self surface];
	bar.tintColor = [self accent];
	bar.titleTextAttributes = @{ NSForegroundColorAttributeName: [self textColor] };
}

@end
