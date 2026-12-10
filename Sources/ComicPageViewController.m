#import "ComicPageViewController.h"
#import "Theme.h"
#import <ImageIO/ImageIO.h>

// Long-edge pixel cap for decoded pages. Keeps memory sane on a 1GB iPad 4
// while leaving headroom to zoom in.
static const CGFloat kMaxPixel = 2560.0;

static dispatch_queue_t DecodeQueue(void) {
	static dispatch_queue_t q;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ q = dispatch_queue_create("comicreader.decode", DISPATCH_QUEUE_SERIAL); });
	return q;
}

static UIImage *DownsampledImage(NSData *data, CGFloat maxPixel) {
	CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
	if (!src) return nil;
	NSMutableDictionary *opts = [@{
		(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
		(id)kCGImageSourceCreateThumbnailWithTransform: @YES,
		(id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixel)
	} mutableCopy];
	// kCGImageSourceShouldCacheImmediately is iOS 7+. On iOS 6 the symbol is NULL, and a nil
	// dictionary key throws, so only add it when it exists.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wtautological-pointer-compare"
	if (&kCGImageSourceShouldCacheImmediately != NULL) {
		opts[(id)kCGImageSourceShouldCacheImmediately] = @YES;
	}
#pragma clang diagnostic pop
	CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
	CFRelease(src);
	if (!cg) return nil;
	UIImage *img = [UIImage imageWithCGImage:cg];
	CGImageRelease(cg);
	return img;
}

@implementation ComicPageViewController {
	CBZArchive *_archive;
	UIScrollView *_scrollView;
	UIImageView *_imageView;
	UIActivityIndicatorView *_spinner;
	CGSize _lastBounds;
}

- (instancetype)initWithArchive:(CBZArchive *)archive index:(NSInteger)index {
	self = [super init];
	if (self) {
		_archive = archive;
		_pageIndex = index;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [Theme background];

	_scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	_scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_scrollView.delegate = self;
	_scrollView.showsHorizontalScrollIndicator = NO;
	_scrollView.showsVerticalScrollIndicator = NO;
	_scrollView.bouncesZoom = YES;
	_scrollView.backgroundColor = [Theme background];
	[self.view addSubview:_scrollView];

	_spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:([Theme isDark] ? UIActivityIndicatorViewStyleWhiteLarge : UIActivityIndicatorViewStyleGray)];
	_spinner.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds));
	_spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
								UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
	[self.view addSubview:_spinner];
	[_spinner startAnimating];

	// No double-tap-to-zoom: it forces every single tap to wait ~0.3s. Pinch still zooms.
	UITapGestureRecognizer *one = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTap:)];
	[_scrollView addGestureRecognizer:one];

	NSInteger idx = _pageIndex;
	CBZArchive *arc = _archive;
	__weak typeof(self) ws = self;
	dispatch_async(DecodeQueue(), ^{
		if (!ws) return; // page was discarded before we got to it
		UIImage *img = nil;
		@autoreleasepool {
			NSData *d = [arc dataForPageAtIndex:(NSUInteger)idx];
			if (d) img = DownsampledImage(d, kMaxPixel);
		}
		dispatch_async(dispatch_get_main_queue(), ^{ [ws showImage:img]; });
	});
}

- (void)showImage:(UIImage *)img {
	[_spinner stopAnimating];
	if (!img) {
		UILabel *l = [[UILabel alloc] initWithFrame:self.view.bounds];
		l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		l.backgroundColor = [UIColor clearColor]; // iOS 6 labels are white by default
		l.textAlignment = NSTextAlignmentCenter;
		l.textColor = [Theme secondaryText];
		l.text = @"Couldn't load this page";
		[self.view addSubview:l];
		return;
	}
	_imageView = [[UIImageView alloc] initWithImage:img];
	[_scrollView addSubview:_imageView];
	_scrollView.contentSize = img.size;
	[self updateZoomReset:YES];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGSize b = _scrollView.bounds.size;
	if (!CGSizeEqualToSize(b, _lastBounds)) {
		_lastBounds = b;
		[self updateZoomReset:YES]; // rotation: refit
	}
}

- (void)updateZoomReset:(BOOL)reset {
	if (!_imageView) return;
	CGSize is = _imageView.image.size;
	CGSize b = _scrollView.bounds.size;
	if (is.width <= 0 || is.height <= 0 || b.width <= 0 || b.height <= 0) return;
	CGFloat fit = MIN(b.width / is.width, b.height / is.height);
	_scrollView.minimumZoomScale = fit;
	_scrollView.maximumZoomScale = MAX(fit * 4.0, 1.0);
	if (reset || _scrollView.zoomScale < fit) _scrollView.zoomScale = fit;
	[self centerImage];
}

- (void)centerImage {
	if (!_imageView) return;
	CGSize b = _scrollView.bounds.size;
	CGRect f = _imageView.frame;
	f.origin.x = f.size.width < b.width ? (b.width - f.size.width) / 2.0 : 0;
	f.origin.y = f.size.height < b.height ? (b.height - f.size.height) / 2.0 : 0;
	_imageView.frame = f;
}

- (BOOL)isZoomedIn {
	return _imageView && _scrollView.zoomScale > _scrollView.minimumZoomScale * 1.02;
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)sv { return _imageView; }
- (void)scrollViewDidZoom:(UIScrollView *)sv { [self centerImage]; }

- (void)singleTap:(UITapGestureRecognizer *)g {
	CGFloat w = self.view.bounds.size.width;
	if (w <= 0) return;
	CGPoint p = [g locationInView:self.view];
	if (self.onTap) self.onTap(p.x / w);
}

- (void)doubleTap:(UITapGestureRecognizer *)g {
	if (!_imageView) return;
	CGFloat minZ = _scrollView.minimumZoomScale;
	if (_scrollView.zoomScale > minZ * 1.01) {
		[_scrollView setZoomScale:minZ animated:YES];
	} else {
		CGFloat target = MIN(minZ * 2.5, _scrollView.maximumZoomScale);
		CGPoint p = [g locationInView:_imageView];
		CGSize b = _scrollView.bounds.size;
		CGFloat w = b.width / target, h = b.height / target;
		[_scrollView zoomToRect:CGRectMake(p.x - w / 2.0, p.y - h / 2.0, w, h) animated:YES];
	}
}

@end
