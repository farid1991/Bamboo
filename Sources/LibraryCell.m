#import "LibraryCell.h"
#import "Theme.h"
#import "Icons.h"

@implementation LibraryCell {
	BOOL _list;
	BOOL _isFolder;
	CGFloat _progress;
	UIView *_stack1, *_stack2;
	UIImageView *_cover, *_icon;
	UIView *_track, *_fill, *_sep;
	UILabel *_title, *_sub, *_chev;
}

+ (CGFloat)gridHeightForWidth:(CGFloat)w {
	return 8 + floor(w * 1.5) + 8 + 34 + 2 + 15 + 6;
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];
		UIView *cv = self.contentView;

		_stack2 = [[UIView alloc] init];
		_stack1 = [[UIView alloc] init];
		for (UIView *s in @[_stack2, _stack1]) {
			s.layer.cornerRadius = 5;
			s.layer.borderWidth = 0.5;
			[cv addSubview:s];
		}

		_cover = [[UIImageView alloc] init];
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		_cover.clipsToBounds = YES;
		_cover.layer.cornerRadius = 5;
		_cover.layer.borderWidth = 0.5;
		[cv addSubview:_cover];

		_icon = [[UIImageView alloc] init];
		_icon.contentMode = UIViewContentModeScaleAspectFit;
		[cv addSubview:_icon];

		_track = [[UIView alloc] init];
		_track.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
		_track.userInteractionEnabled = NO;
		_fill = [[UIView alloc] init];
		[cv addSubview:_track];
		[cv addSubview:_fill];

		_title = [[UILabel alloc] init];
		_sub = [[UILabel alloc] init];
		_title.backgroundColor = [UIColor clearColor]; // iOS 6 labels are white by default
		_sub.backgroundColor = [UIColor clearColor];
		_sub.font = [UIFont systemFontOfSize:12];
		_chev = [[UILabel alloc] init];
		_chev.backgroundColor = [UIColor clearColor];
		_chev.text = @"›";
		_chev.font = [UIFont systemFontOfSize:26];
		_chev.textAlignment = NSTextAlignmentCenter;
		_sep = [[UIView alloc] init];
		for (UIView *v in @[_title, _sub, _chev, _sep]) [cv addSubview:v];
	}
	return self;
}

- (void)setHighlighted:(BOOL)highlighted {
	[super setHighlighted:highlighted];
	self.contentView.alpha = highlighted ? 0.6 : 1.0;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.representedRel = nil;
	_cover.image = nil;
}

- (void)configureWithItem:(LibraryItem *)item list:(BOOL)list cover:(UIImage *)cover {
	_list = list;
	_isFolder = item.isFolder;
	_progress = item.progress;

	UIColor *surface = [Theme surface], *sep = [Theme separator];
	_title.text = item.displayName;
	_sub.text = item.subtitle;
	_title.textColor = [Theme textColor];
	_sub.textColor = [Theme secondaryText];
	_chev.textColor = [Theme secondaryText];
	_title.font = [UIFont boldSystemFontOfSize:(list ? 16 : 13)];
	_title.numberOfLines = list ? 1 : 2;
	_title.lineBreakMode = NSLineBreakByTruncatingTail;

	_cover.backgroundColor = surface;
	_cover.layer.borderColor = sep.CGColor;
	for (UIView *s in @[_stack1, _stack2]) {
		s.backgroundColor = surface;
		s.layer.borderColor = sep.CGColor;
		s.hidden = !item.isFolder;
	}
	_sep.backgroundColor = sep;
	_sep.hidden = !list;
	_chev.hidden = !(list && item.isFolder);
	_fill.backgroundColor = [Theme accent];

	_cover.image = cover;
	if (item.isFolder) {
		_icon.image = [Icons folderImageWithColor:sep];
		_icon.hidden = (cover != nil);
	} else {
		_icon.image = nil;
		_icon.hidden = YES;
	}
	[self setNeedsLayout];
}

- (void)setCover:(UIImage *)image {
	_cover.image = image;
	_icon.hidden = (image != nil) || !_isFolder;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat w = self.contentView.bounds.size.width;
	CGFloat h = self.contentView.bounds.size.height;
	CGRect cr;
	CGFloat dy1, dy2, dx1, dx2;

	if (_list) {
		cr = CGRectMake(16, 10, 48, 72);
		dy1 = 3; dy2 = 6; dx1 = 3; dx2 = 6;
		_title.frame = CGRectMake(78, 18, w - 78 - 40, 22);
		_sub.frame = CGRectMake(78, 44, w - 78 - 16, 18);
		_chev.frame = CGRectMake(w - 36, 29, 24, 30);
		_sep.frame = CGRectMake(78, h - 0.5, w - 78, 0.5);
	} else {
		cr = CGRectMake(0, 8, w, floor(w * 1.5));
		dy1 = 4; dy2 = 8; dx1 = 6; dx2 = 12;
		_title.frame = CGRectMake(0, CGRectGetMaxY(cr) + 8, w, 34);
		_sub.frame = CGRectMake(0, CGRectGetMaxY(cr) + 8 + 34 + 2, w, 15);
		_title.textAlignment = NSTextAlignmentLeft;
	}

	_cover.frame = cr;
	_stack1.frame = CGRectMake(cr.origin.x + dx1, cr.origin.y - dy1, cr.size.width - 2 * dx1, cr.size.height);
	_stack2.frame = CGRectMake(cr.origin.x + dx2, cr.origin.y - dy2, cr.size.width - 2 * dx2, cr.size.height);

	CGFloat iw = cr.size.width * 0.6;
	_icon.frame = CGRectMake(CGRectGetMidX(cr) - iw / 2, CGRectGetMidY(cr) - iw * 0.4, iw, iw * 0.8);

	BOOL showProgress = !_isFolder && _progress > 0;
	_track.hidden = _fill.hidden = !showProgress;
	_track.frame = CGRectMake(cr.origin.x, CGRectGetMaxY(cr) - 3, cr.size.width, 3);
	_fill.frame = CGRectMake(cr.origin.x, CGRectGetMaxY(cr) - 3, cr.size.width * _progress, 3);
}

@end
