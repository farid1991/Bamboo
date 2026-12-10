#import "ReaderViewController.h"
#import "ComicPageViewController.h"
#import "ProgressStore.h"
#import "LibraryStore.h"
#import "Theme.h"
#import <QuartzCore/QuartzCore.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// Fraction of the screen width on each side that turns the page. The middle toggles the bars.
static const CGFloat kEdgeZone = 0.15;
// Length of the slide when a page is turned by tapping.
static const CFTimeInterval kTurnDuration = 0.16;
// Swipe-down-to-exit: how far (points) or how fast (points/sec) a downward swipe must go.
static const CGFloat kExitDistance = 110.0;
static const CGFloat kExitVelocity = 900.0;
// A swipe only counts as "down" if it is this many times more vertical than horizontal,
// so ordinary left/right page-turn swipes never trigger it.
static const CGFloat kExitVerticalBias = 2.0;

@interface ReaderViewController () <UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate>
@end

@implementation ReaderViewController {
	CBZArchive *_archive;
	NSString *_relPath;
	UIPageViewController *_pageVC;
	NSInteger _index;
	BOOL _rtl;
	BOOL _barsHidden;
	BOOL _busy;
	UIView *_bottomBar;
	UISlider *_slider;
	UILabel *_pageLabel;
	UIBarButtonItem *_dirItem;
}

- (instancetype)initWithArchive:(CBZArchive *)archive relPath:(NSString *)relPath {
	self = [super init];
	if (self) {
		_archive = archive;
		_relPath = [relPath copy];
	}
	return self;
}

- (NSInteger)count { return (NSInteger)_archive.pageCount; }

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [Theme background];
	if ([self respondsToSelector:@selector(setAutomaticallyAdjustsScrollViewInsets:)]) { // iOS 7+
		self.automaticallyAdjustsScrollViewInsets = NO;
	}

	NSDictionary *info = [ProgressStore infoForComic:_relPath];
	_index = MAX(0, MIN([info[@"page"] integerValue], [self count] - 1));
	_rtl = [LibraryStore effectiveIsManga:_relPath];

	_pageVC = [[UIPageViewController alloc]
		initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll
		  navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal
						options:@{ UIPageViewControllerOptionInterPageSpacingKey: @20 }];
	_pageVC.dataSource = self;
	_pageVC.delegate = self;
	[self addChildViewController:_pageVC];
	_pageVC.view.frame = self.view.bounds;
	_pageVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_pageVC.view];
	[_pageVC didMoveToParentViewController:self];
	[_pageVC setViewControllers:@[[self pageControllerForIndex:_index]]
					  direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];

	// Make the swipe-settle snap a bit quicker.
	for (UIView *v in _pageVC.view.subviews) {
		if ([v isKindOfClass:[UIScrollView class]]) {
			((UIScrollView *)v).decelerationRate = UIScrollViewDecelerationRateFast;
			((UIScrollView *)v).directionalLockEnabled = YES;
		}
	}

	// Bottom bar: slider + page label.
	CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
	_bottomBar = [[UIView alloc] initWithFrame:CGRectMake(0, H - 52, W, 52)];
	_bottomBar.backgroundColor = [[Theme surface] colorWithAlphaComponent:0.94];
	_bottomBar.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	_slider = [[UISlider alloc] initWithFrame:CGRectMake(16, 10, W - 16 - 96, 32)];
	_slider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_slider.minimumValue = 0;
	_slider.maximumValue = MAX(1, (float)([self count] - 1));
	_slider.continuous = NO;
	_slider.minimumTrackTintColor = [Theme accent];
	[_slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
	[_bottomBar addSubview:_slider];
	_pageLabel = [[UILabel alloc] initWithFrame:CGRectMake(W - 80, 10, 70, 32)];
	_pageLabel.backgroundColor = [UIColor clearColor]; // iOS 6 labels are white by default
	_pageLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	_pageLabel.textColor = [Theme textColor];
	_pageLabel.textAlignment = NSTextAlignmentRight;
	_pageLabel.font = [UIFont systemFontOfSize:14];
	[_bottomBar addSubview:_pageLabel];
	[self.view addSubview:_bottomBar];

	// Swipe down anywhere on the page to go back to the library.
	UIPanGestureRecognizer *exitPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleExitPan:)];
	exitPan.maximumNumberOfTouches = 1;
	exitPan.delegate = self;
	[self.view addGestureRecognizer:exitPan];

	_dirItem = [[UIBarButtonItem alloc] initWithTitle:@"" style:UIBarButtonItemStylePlain
											   target:self action:@selector(toggleDirection)];
	self.navigationItem.rightBarButtonItem = _dirItem;

	[self applyDirectionUI];
	[self updateChrome];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	// Hide clock / wifi / battery while reading (app-level, since the plist turns off per-screen control).
	// Not on iOS 6: its navigation bar doesn't follow the status bar reliably (gap above the bar while
	// reading, bar stuck under the status bar afterwards), so the status bar simply stays visible there.
	if ([self bbHidesStatusBar]) {
		[[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:UIStatusBarAnimationFade];
	}
	[self bbUpdateStatusBar];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	if ([self bbHidesStatusBar]) {
		[[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
	}
	[self saveProgress];
	if (self.isMovingFromParentViewController) {
		[self.navigationController setNavigationBarHidden:NO animated:animated];
	}
}

- (BOOL)bbHidesStatusBar {
	return [self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)]; // iOS 7+
}

// iOS 7+ only.
- (void)bbUpdateStatusBar {
	if ([self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)]) [self setNeedsStatusBarAppearanceUpdate];
}

// The status bar (clock, wifi, battery) is always hidden while reading.
- (BOOL)prefersStatusBarHidden { return YES; }
- (UIStatusBarAnimation)preferredStatusBarUpdateAnimation { return UIStatusBarAnimationFade; }

#pragma mark - Swipe down to exit

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
	if (![g isKindOfClass:[UIPanGestureRecognizer class]]) return YES;
	UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)g;
	CGPoint v = [pan velocityInView:self.view];
	// Must be a clearly downward swipe, not a sideways page turn.
	if (v.y <= 0 || fabs(v.y) < fabs(v.x) * kExitVerticalBias) return NO;
	// Not while zoomed in: dragging then pans the image.
	ComicPageViewController *cur = (ComicPageViewController *)_pageVC.viewControllers.firstObject;
	if (cur.isZoomedIn) return NO;
	// Not on the page slider.
	if (!_barsHidden && CGRectContainsPoint(_bottomBar.frame, [pan locationInView:self.view])) return NO;
	return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
	return YES;
}

- (void)handleExitPan:(UIPanGestureRecognizer *)pan {
	CGFloat dy = MAX(0, [pan translationInView:self.view].y);
	UIGestureRecognizerState st = pan.state;

	if (st == UIGestureRecognizerStateChanged) {
		_pageVC.view.transform = CGAffineTransformMakeTranslation(0, dy * 0.8);
		_pageVC.view.alpha = MAX(0.4, 1.0 - dy / 700.0);
		return;
	}
	if (st != UIGestureRecognizerStateEnded && st != UIGestureRecognizerStateCancelled && st != UIGestureRecognizerStateFailed) return;

	CGFloat vy = [pan velocityInView:self.view].y;
	if (st == UIGestureRecognizerStateEnded && (dy > kExitDistance || vy > kExitVelocity)) {
		CGFloat H = self.view.bounds.size.height;
		[UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
			self->_pageVC.view.transform = CGAffineTransformMakeTranslation(0, H);
			self->_pageVC.view.alpha = 0.0;
			self->_bottomBar.alpha = 0.0;
		} completion:^(BOOL done) {
			[self.navigationController popViewControllerAnimated:NO];
		}];
	} else {
		// Not far enough: spring back.
		[UIView animateWithDuration:0.2 animations:^{
			self->_pageVC.view.transform = CGAffineTransformIdentity;
			self->_pageVC.view.alpha = 1.0;
		}];
	}
}

#pragma mark - Pages

- (ComicPageViewController *)pageControllerForIndex:(NSInteger)i {
	if (i < 0 || i >= [self count]) return nil;
	ComicPageViewController *vc = [[ComicPageViewController alloc] initWithArchive:_archive index:i];
	__weak typeof(self) ws = self;
	vc.onTap = ^(CGFloat fx) { [ws handleTapAtFraction:fx]; };
	return vc;
}

- (UIViewController *)pageViewController:(UIPageViewController *)pvc viewControllerBeforeViewController:(UIViewController *)vc {
	NSInteger i = ((ComicPageViewController *)vc).pageIndex;
	return [self pageControllerForIndex:_rtl ? i + 1 : i - 1];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pvc viewControllerAfterViewController:(UIViewController *)vc {
	NSInteger i = ((ComicPageViewController *)vc).pageIndex;
	return [self pageControllerForIndex:_rtl ? i - 1 : i + 1];
}

- (void)pageViewController:(UIPageViewController *)pvc willTransitionToViewControllers:(NSArray<UIViewController *> *)pending {
	_busy = YES;
}

- (void)pageViewController:(UIPageViewController *)pvc didFinishAnimating:(BOOL)finished
	previousViewControllers:(NSArray<UIViewController *> *)previous transitionCompleted:(BOOL)completed {
	_busy = NO;
	if (completed) {
		ComicPageViewController *c = (ComicPageViewController *)pvc.viewControllers.firstObject;
		[self setCurrentIndex:c.pageIndex];
	}
}

- (void)setCurrentIndex:(NSInteger)i {
	_index = i;
	[self updateChrome];
	[self saveProgress];
}

// "Visual forward" = the new page slides in from the right.
// Tap and slider turns use a short slide of our own, since UIPageViewController's is fixed and slow.
- (void)goToIndex:(NSInteger)target visualForward:(BOOL)fwd animated:(BOOL)animated {
	ComicPageViewController *vc = [self pageControllerForIndex:target];
	if (!vc || _busy) return;
	if (animated) {
		CATransition *t = [CATransition animation];
		t.type = kCATransitionPush;
		t.subtype = fwd ? kCATransitionFromRight : kCATransitionFromLeft;
		t.duration = kTurnDuration;
		t.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
		[_pageVC.view.layer addAnimation:t forKey:@"quickTurn"];
	}
	[_pageVC setViewControllers:@[vc]
					  direction:fwd ? UIPageViewControllerNavigationDirectionForward : UIPageViewControllerNavigationDirectionReverse
					   animated:NO completion:nil];
	[self setCurrentIndex:target];
}

#pragma mark - UI

- (void)handleTapAtFraction:(CGFloat)fx {
	if (fx > 1.0 - kEdgeZone || fx < kEdgeZone) {
		BOOL right = fx > 0.5;
		NSInteger target = right ? (_rtl ? _index - 1 : _index + 1)
								 : (_rtl ? _index + 1 : _index - 1);
		[self goToIndex:target visualForward:right animated:YES];
	} else {
		[self toggleBars];
	}
}

- (void)toggleBars {
	_barsHidden = !_barsHidden;
	[self.navigationController setNavigationBarHidden:_barsHidden animated:YES];
	[UIView animateWithDuration:0.25 animations:^{ self->_bottomBar.alpha = self->_barsHidden ? 0 : 1; }];
	[self bbUpdateStatusBar];
}

- (void)sliderChanged:(UISlider *)s {
	NSInteger t = (NSInteger)lroundf(s.value);
	if (t == _index) return;
	BOOL fwd = _rtl ? (t < _index) : (t > _index);
	[self goToIndex:t visualForward:fwd animated:NO];
}

- (void)toggleDirection {
	_rtl = !_rtl;
	[LibraryStore setType:(_rtl ? LibraryTypeManga : LibraryTypeComic) forRel:_relPath];
	[self applyDirectionUI];
	// Re-seat the current page so the page controller drops its cached neighbours.
	[_pageVC setViewControllers:@[[self pageControllerForIndex:_index]]
					  direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];
}

- (void)applyDirectionUI {
	_dirItem.title = _rtl ? @"Manga (RTL)" : @"Comic (LTR)";
	_slider.transform = _rtl ? CGAffineTransformMakeScale(-1, 1) : CGAffineTransformIdentity;
}

- (void)updateChrome {
	self.title = [NSString stringWithFormat:@"%ld / %ld", (long)_index + 1, (long)[self count]];
	_pageLabel.text = self.title;
	_slider.value = (float)_index;
}

- (void)saveProgress {
	[ProgressStore saveComic:_relPath page:_index total:[self count]];
}

@end
