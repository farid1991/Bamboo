#import "AppDelegate.h"
#import "LibraryViewController.h"
#import "Theme.h"

// By default a UINavigationController decides the status bar itself and ignores the screen on top.
// This lets the reader hide it.
@interface StatusBarNavigationController : UINavigationController
@end
@implementation StatusBarNavigationController
- (UIViewController *)childViewControllerForStatusBarHidden { return self.topViewController; }
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	LibraryViewController *lib = [[LibraryViewController alloc] initWithRelPath:@""];
	UINavigationController *nav = [[StatusBarNavigationController alloc] initWithRootViewController:lib];
	[Theme styleNavigationBar:nav.navigationBar];
	self.window.backgroundColor = [Theme background];
	self.window.rootViewController = nav;
	[self.window makeKeyAndVisible];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged) name:ThemeDidChangeNotification object:nil];
	return YES;
}

- (void)themeChanged {
	self.window.backgroundColor = [Theme background];
	UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
	[Theme styleNavigationBar:nav.navigationBar];
}

@end
