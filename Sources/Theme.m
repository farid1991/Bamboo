#import "Theme.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

NSString *const ThemeDidChangeNotification = @"ThemeDidChangeNotification";
static NSString *const kDarkKey = @"DarkMode";

#define RGB(r, g, b) [UIColor colorWithRed:(r) / 255.0 green:(g) / 255.0 blue:(b) / 255.0 alpha:1.0]

// iOS 6 has no setBarTintColor:, which is a cheap way to tell it apart from iOS 7+.
static BOOL IsIOS6(void) {
	static BOOL v;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ v = ![UINavigationBar instancesRespondToSelector:@selector(setBarTintColor:)]; });
	return v;
}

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
// Light mode on iOS 6 uses the classic bluish-grey background, black text and #4C566C secondary text.
+ (UIColor *)background    { return [self isDark] ? RGB(38, 38, 42)    : (IsIOS6() ? RGB(226, 231, 237) : RGB(244, 244, 247)); }
+ (UIColor *)surface       { return [self isDark] ? RGB(50, 50, 55)    : RGB(255, 255, 255); }
+ (UIColor *)separator     { return [self isDark] ? RGB(74, 74, 80)    : (IsIOS6() ? RGB(171, 171, 171) : RGB(214, 214, 220)); }
+ (UIColor *)textColor     { return [self isDark] ? RGB(242, 242, 245) : (IsIOS6() ? RGB(0, 0, 0) : RGB(28, 28, 30)); }
+ (UIColor *)secondaryText { return [self isDark] ? RGB(160, 160, 168) : (IsIOS6() ? RGB(76, 86, 108) : RGB(110, 110, 118)); }
+ (UIColor *)accent        { return RGB(26, 141, 45); } // #1a8d2d, same in light and dark

+ (void)styleNavigationBar:(UINavigationBar *)bar {
	if (!bar) return;
	bar.barStyle = [self isDark] ? UIBarStyleBlack : UIBarStyleDefault;
	BOOL ios7 = [bar respondsToSelector:@selector(setBarTintColor:)];
	UIStatusBarStyle dark = ios7 ? UIStatusBarStyleLightContent : UIStatusBarStyleBlackOpaque;
	[[UIApplication sharedApplication] setStatusBarStyle:[self isDark] ? dark : UIStatusBarStyleDefault];
	if (ios7) {
		bar.barTintColor = [self surface];
		bar.tintColor = [self accent];
	} else {
		// iOS 6: tintColor colours the whole bar, so the accent becomes the bar colour.
		bar.tintColor = [self accent];
	}
	bar.titleTextAttributes = @{ NSForegroundColorAttributeName: [self textColor] };
}

@end
