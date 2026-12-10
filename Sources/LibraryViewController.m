#import "LibraryViewController.h"
#import "LibraryStore.h"
#import "LibraryCell.h"
#import "CoverLoader.h"
#import "CBZArchive.h"
#import "ReaderViewController.h"
#import "ProgressStore.h"
#import "Theme.h"
#import "Icons.h"
#import "BBAlert.h"

@interface LibraryViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UISearchBarDelegate>
@end

@implementation LibraryViewController {
	NSString *_rel;
	NSArray<LibraryItem *> *_items;
	UICollectionView *_cv;
	UILabel *_emptyLabel;
	UIRefreshControl *_refresh;
	UIBarButtonItem *_addItem, *_viewItem, *_themeItem, *_searchItem;
	UISearchBar *_searchBar;
	NSString *_query;
	NSString *_emptyText;
	CGFloat _lastWidth;
}

- (instancetype)initWithRelPath:(NSString *)rel {
	self = [super init];
	if (self) _rel = [rel copy] ?: @"";
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = _rel.length ? _rel.lastPathComponent : @"Bamboo";
	[LibraryStore ensureRoot];

	UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
	_cv = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
	_cv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_cv.alwaysBounceVertical = YES;
	_cv.dataSource = self;
	_cv.delegate = self;
	[_cv registerClass:[LibraryCell class] forCellWithReuseIdentifier:@"cell"];
	[self.view addSubview:_cv];

	_refresh = [[UIRefreshControl alloc] init];
	[_refresh addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	if ([_cv respondsToSelector:@selector(setRefreshControl:)]) {
		_cv.refreshControl = _refresh;
	} else {
		[_cv addSubview:_refresh];
	}

	UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
	lp.minimumPressDuration = 0.45;
	[_cv addGestureRecognizer:lp];

	_emptyLabel = [[UILabel alloc] init];
	_emptyLabel.backgroundColor = [UIColor clearColor]; // iOS 6 labels are white by default
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyText = _rel.length
		? @"This folder is empty.\n\nGo back, then long-press a comic and choose Move to Folder."
		: [NSString stringWithFormat:@"No comics yet.\n\nCopy .cbz, .pdf, .epub or .cbt files to\n%@\nthen pull down to refresh,\nor tap + to make a folder.", [LibraryStore rootPath]];
	_emptyLabel.text = _emptyText;
	if ([_cv respondsToSelector:@selector(setKeyboardDismissMode:)]) { // iOS 7+
		_cv.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
	}

	_addItem = [[UIBarButtonItem alloc] initWithImage:[Icons plusIcon] style:UIBarButtonItemStylePlain target:self action:@selector(newFolderTapped)];
	_viewItem = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleViewMode)];
	_themeItem = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleTheme)];
	_searchItem = [[UIBarButtonItem alloc] initWithImage:[Icons searchIcon] style:UIBarButtonItemStylePlain target:self action:@selector(searchTapped)];
	self.navigationItem.rightBarButtonItems = @[_addItem, _viewItem, _themeItem, _searchItem];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged) name:ThemeDidChangeNotification object:nil];
	[self applyTheme];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
	[self reload];
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self bbFixNavBarForIOS6];
}

// iOS 6: the reader hides the status bar, and when it comes back during the pop transition the
// navigation bar can be left at y = 0, half under the status bar, with the content shifted up.
// Hiding and re-showing the bar without animation makes the navigation controller lay itself out again.
- (void)bbFixNavBarForIOS6 {
	UINavigationController *nav = self.navigationController;
	if (!nav || [self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)]) return; // iOS 7+ handles this
	UIApplication *app = [UIApplication sharedApplication];
	if (app.statusBarHidden || nav.navigationBarHidden) return;
	CGSize sb = app.statusBarFrame.size;
	CGFloat h = MIN(sb.width, sb.height);
	if (nav.navigationBar.frame.origin.y >= h - 0.5) return;
	[nav setNavigationBarHidden:YES animated:NO];
	[nav setNavigationBarHidden:NO animated:NO];
	if (nav.navigationBar.frame.origin.y < h - 0.5) { // last resort
		CGRect f = nav.navigationBar.frame;
		f.origin.y = h;
		nav.navigationBar.frame = f;
	}
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	if (fabs(_cv.bounds.size.width - _lastWidth) > 0.5) {
		_lastWidth = _cv.bounds.size.width;
		[_cv.collectionViewLayout invalidateLayout];
	}
}

- (void)themeChanged { [self applyTheme]; }

- (void)applyTheme {
	self.view.backgroundColor = [Theme background];
	_cv.backgroundColor = [Theme background];
	_emptyLabel.textColor = [Theme secondaryText];
	[Theme styleNavigationBar:self.navigationController.navigationBar];
	_viewItem.image = [LibraryStore isListMode] ? [Icons gridIcon] : [Icons listIcon];
	_themeItem.image = [Theme isDark] ? [Icons sunIcon] : [Icons moonIcon];
	_searchBar.barStyle = [Theme isDark] ? UIBarStyleBlack : UIBarStyleDefault;
	[_cv reloadData];
}

- (void)reload {
	BOOL searching = _query.length > 0;
	_items = searching ? [LibraryStore itemsMatching:_query under:_rel] : [LibraryStore itemsInRel:_rel];
	_emptyLabel.text = searching ? [NSString stringWithFormat:@"No results for “%@”.", _query] : _emptyText;
	// iOS 6 can leave the old backgroundView in the hierarchy after it is set to nil, so also hide
	// and detach the label explicitly.
	BOOL empty = (_items.count == 0);
	_emptyLabel.hidden = !empty;
	if (empty) {
		_cv.backgroundView = _emptyLabel;
	} else {
		_cv.backgroundView = nil;
		[_emptyLabel removeFromSuperview];
	}
	[_cv reloadData];
	[_refresh endRefreshing];
}

#pragma mark - Search

- (void)searchTapped {
	if (_searchBar) { [_searchBar becomeFirstResponder]; return; }
	_searchBar = [[UISearchBar alloc] init];
	_searchBar.delegate = self;
	_searchBar.placeholder = _rel.length ? @"Search this folder" : @"Search library";
	if ([_searchBar respondsToSelector:@selector(setSearchBarStyle:)]) { // iOS 7+
		_searchBar.searchBarStyle = UISearchBarStyleMinimal;
	}
	_searchBar.barStyle = [Theme isDark] ? UIBarStyleBlack : UIBarStyleDefault;
	_searchBar.tintColor = [Theme accent];
	_searchBar.showsCancelButton = YES;
	_searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	_searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
	CGFloat w = MAX(220, MIN(420, self.view.bounds.size.width - 340));
	_searchBar.frame = CGRectMake(0, 0, w, 44);
	self.navigationItem.titleView = _searchBar;
	[_searchBar becomeFirstResponder];
}

- (void)endSearch {
	[_searchBar resignFirstResponder];
	_searchBar = nil;
	_query = nil;
	self.navigationItem.titleView = nil;
	[self reload];
}

- (void)searchBar:(UISearchBar *)sb textDidChange:(NSString *)text {
	_query = [text copy];
	[self reload];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)sb { [sb resignFirstResponder]; }
- (void)searchBarCancelButtonClicked:(UISearchBar *)sb { [self endSearch]; }

#pragma mark - Toolbar actions

- (void)toggleViewMode {
	[LibraryStore setListMode:![LibraryStore isListMode]];
	_viewItem.image = [LibraryStore isListMode] ? [Icons gridIcon] : [Icons listIcon];
	[_cv.collectionViewLayout invalidateLayout];
	[_cv reloadData];
}

- (void)toggleTheme { [Theme toggle]; }

#pragma mark - Collection view

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
	return (NSInteger)_items.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	LibraryCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:ip];
	LibraryItem *it = _items[ip.item];
	cell.representedRel = it.relPath;

	UIImage *cached = [CoverLoader cachedCoverForItem:it];
	[cell configureWithItem:it list:[LibraryStore isListMode] cover:cached];
	if (!cached) {
		__weak LibraryCell *weakCell = cell;
		NSString *rel = it.relPath;
		[CoverLoader loadCoverForItem:it completion:^(UIImage *img) {
			LibraryCell *c = weakCell;
			if (c && img && [c.representedRel isEqualToString:rel]) [c setCover:img];
		}];
	}
	return cell;
}

- (UIEdgeInsets)gridInsets { return UIEdgeInsetsMake(12, 16, 20, 16); }

- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l sizeForItemAtIndexPath:(NSIndexPath *)ip {
	CGFloat W = cv.bounds.size.width;
	if ([LibraryStore isListMode]) return CGSizeMake(W, 92);
	UIEdgeInsets in = [self gridInsets];
	CGFloat gap = 12, avail = W - in.left - in.right;
	NSInteger cols = MAX(2, (NSInteger)floor((avail + gap) / (170 + gap)));
	CGFloat cw = floor((avail - (cols - 1) * gap) / cols);
	return CGSizeMake(cw, [LibraryCell gridHeightForWidth:cw]);
}

- (UIEdgeInsets)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l insetForSectionAtIndex:(NSInteger)s {
	return [LibraryStore isListMode] ? UIEdgeInsetsMake(0, 0, 16, 0) : [self gridInsets];
}

- (CGFloat)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l minimumLineSpacingForSectionAtIndex:(NSInteger)s {
	return [LibraryStore isListMode] ? 0 : 14;
}

- (CGFloat)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l minimumInteritemSpacingForSectionAtIndex:(NSInteger)s {
	return [LibraryStore isListMode] ? 0 : 12;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	LibraryItem *it = _items[ip.item];
	if (it.isFolder) {
		[self.navigationController pushViewController:[[LibraryViewController alloc] initWithRelPath:it.relPath] animated:YES];
		return;
	}
	CBZArchive *archive = [[CBZArchive alloc] initWithPath:[LibraryStore absolutePathForRel:it.relPath]];
	if (archive.pageCount == 0) {
		[self showMessage:@"Can't open" text:archive.failureReason ?: @"No readable pages found."];
		return;
	}
	[self.navigationController pushViewController:[[ReaderViewController alloc] initWithArchive:archive relPath:it.relPath] animated:YES];
}

#pragma mark - Alerts

- (void)showMessage:(NSString *)title text:(NSString *)text {
	[BBAlert alertWithTitle:title message:text text:nil placeholder:nil buttons:@[] cancel:@"OK" handler:nil];
}

#pragma mark - New folder

- (void)newFolderTapped {
	[self promptNewFolderThen:nil];
}

// Asks for a type, then a name, creates the folder in the current location, then calls `then` with its rel path.
// iOS 6 can't lay out a text field above three stacked alert buttons (the field covers the message),
// so the type is picked in an action sheet first and the name is asked in a plain two-button alert.
- (void)promptNewFolderThen:(void (^)(NSString *newRel))then {
	[BBAlert sheetWithTitle:@"New Folder"
					buttons:@[@"Comic (left to right)", @"Manga (right to left)"]
				destructive:-1
					 cancel:@"Cancel"
				   fromView:self.view
					   rect:[self anchorRectForCell:nil]
					handler:^(NSInteger index, NSString *unused) {
		[self promptNewFolderNameForType:(index == 0 ? LibraryTypeComic : LibraryTypeManga) then:then];
	}];
}

- (void)promptNewFolderNameForType:(LibraryType)type then:(void (^)(NSString *newRel))then {
	[BBAlert alertWithTitle:(type == LibraryTypeManga ? @"New Manga Folder" : @"New Comic Folder")
					message:nil
					   text:@"" placeholder:@"Series name"
					buttons:@[@"Create"]
					 cancel:@"Cancel"
					handler:^(NSInteger index, NSString *text) {
		NSString *name = [LibraryStore validName:text];
		if (!name) { [self showMessage:@"Invalid name" text:@"Use a name without / or : and not starting with a dot."]; return; }
		NSString *newRel = self->_rel.length ? [self->_rel stringByAppendingPathComponent:name] : name;
		NSString *abs = [LibraryStore absolutePathForRel:newRel];
		if ([[NSFileManager defaultManager] fileExistsAtPath:abs]) { [self showMessage:@"Already exists" text:@"Something with that name is already here."]; return; }
		NSError *err = nil;
		if (![[NSFileManager defaultManager] createDirectoryAtPath:abs withIntermediateDirectories:NO attributes:nil error:&err]) {
			[self showMessage:@"Couldn't create folder" text:err.localizedDescription ?: @"Unknown error."];
			return;
		}
		[LibraryStore setType:type forRel:newRel];
		[self reload];
		if (then) then(newRel);
	}];
}

#pragma mark - Long-press menu

- (void)longPress:(UILongPressGestureRecognizer *)g {
	if (g.state != UIGestureRecognizerStateBegan) return;
	NSIndexPath *ip = [_cv indexPathForItemAtPoint:[g locationInView:_cv]];
	if (!ip) return;
	[self showMenuForItem:_items[ip.item] fromCell:[_cv cellForItemAtIndexPath:ip]];
}

- (CGRect)anchorRectForCell:(UIView *)cell {
	return cell ? cell.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
}

- (void)showMenuForItem:(LibraryItem *)item fromCell:(UIView *)cell {
	BOOL manga = [LibraryStore effectiveIsManga:item.relPath];
	NSMutableArray<NSString *> *titles = [NSMutableArray array];
	NSMutableArray *actions = [NSMutableArray array];
	void (^add)(NSString *, void (^)(void)) = ^(NSString *t, void (^blk)(void)) {
		[titles addObject:t];
		[actions addObject:[blk copy]];
	};

	add([(manga ? @"" : @"✓ ") stringByAppendingString:@"Comic (left to right)"], ^{
		[LibraryStore setType:LibraryTypeComic forRel:item.relPath]; [self reload];
	});
	add([(manga ? @"✓ " : @"") stringByAppendingString:@"Manga (right to left)"], ^{
		[LibraryStore setType:LibraryTypeManga forRel:item.relPath]; [self reload];
	});
	add(@"Move to Folder…", ^{ [self showMoveMenuForItem:item fromCell:cell]; });
	add(@"Rename…", ^{ [self promptRenameItem:item]; });
	if (!item.isFolder) {
		add(@"Reset Progress", ^{ [ProgressStore clearComic:item.relPath]; [self reload]; });
	}
	add(@"Delete…", ^{ [self confirmDeleteItem:item]; });

	[BBAlert sheetWithTitle:item.displayName buttons:titles destructive:(NSInteger)titles.count - 1 cancel:@"Cancel"
				   fromView:(cell ?: self.view) rect:[self anchorRectForCell:cell]
				    handler:^(NSInteger index, NSString *text) {
		((void (^)(void))actions[index])();
	}];
}

- (void)confirmDeleteItem:(LibraryItem *)item {
	NSString *msg = item.isFolder
		? @"This permanently deletes the folder and everything inside it."
		: @"This permanently deletes the file.";
	[BBAlert alertWithTitle:[NSString stringWithFormat:@"Delete “%@”?", item.displayName]
					message:msg text:nil placeholder:nil buttons:@[@"Delete"] cancel:@"Cancel"
					handler:^(NSInteger index, NSString *text) {
		NSError *err = nil;
		if (![LibraryStore deleteItemAtRel:item.relPath error:&err]) {
			[self showMessage:@"Couldn't delete" text:err.localizedDescription ?: @"Unknown error."];
		}
		[self reload];
	}];
}

- (void)promptRenameItem:(LibraryItem *)item {
	[BBAlert alertWithTitle:@"Rename" message:nil text:item.displayName placeholder:nil
					buttons:@[@"Rename"] cancel:@"Cancel"
					handler:^(NSInteger index, NSString *text) {
		NSString *name = [LibraryStore validName:text];
		if (!name) { [self showMessage:@"Invalid name" text:@"Use a name without / or : and not starting with a dot."]; return; }
		NSString *ext = item.isFolder ? @"" : item.fileName.pathExtension;
		NSString *newFile = ext.length ? [name stringByAppendingPathExtension:ext] : name;
		NSString *parent = [item.relPath stringByDeletingLastPathComponent];
		[self performMoveFromRel:item.relPath toRel:[parent stringByAppendingPathComponent:newFile]];
	}];
}

#pragma mark - Moving

- (void)showMoveMenuForItem:(LibraryItem *)item fromCell:(UIView *)cell {
	NSMutableArray<NSString *> *dests = [NSMutableArray array];
	if (_rel.length) [dests addObject:@""];
	NSString *own = [item.relPath stringByAppendingString:@"/"];
	for (NSString *f in [LibraryStore allFolderRelsUnder:@"" depth:4]) {
		if ([f isEqualToString:_rel]) continue;                         // already here
		if (item.isFolder && ([f isEqualToString:item.relPath] || [f hasPrefix:own])) continue; // not into itself
		[dests addObject:f];
	}
	NSMutableArray<NSString *> *shownDests = [NSMutableArray array];
	NSMutableArray<NSString *> *titles = [NSMutableArray array];
	for (NSString *d in dests) {
		if (shownDests.count >= 14) break;
		[shownDests addObject:d];
		[titles addObject:d.length ? [d stringByReplacingOccurrencesOfString:@"/" withString:@" › "] : @"Library (top level)"];
	}
	[titles addObject:@"New Folder…"];

	[BBAlert sheetWithTitle:@"Move to…" buttons:titles destructive:-1 cancel:@"Cancel"
				   fromView:(cell ?: self.view) rect:[self anchorRectForCell:cell]
				    handler:^(NSInteger index, NSString *text) {
		if (index < (NSInteger)shownDests.count) {
			NSString *d = shownDests[index];
			NSString *newRel = d.length ? [d stringByAppendingPathComponent:item.fileName] : item.fileName;
			[self performMoveFromRel:item.relPath toRel:newRel];
		} else {
			[self promptNewFolderThen:^(NSString *newRel) {
				[self performMoveFromRel:item.relPath toRel:[newRel stringByAppendingPathComponent:item.fileName]];
			}];
		}
	}];
}

- (void)performMoveFromRel:(NSString *)oldRel toRel:(NSString *)newRel {
	if ([oldRel isEqualToString:newRel]) return;
	if ([[NSFileManager defaultManager] fileExistsAtPath:[LibraryStore absolutePathForRel:newRel]]) {
		[self showMessage:@"Already exists" text:@"Something with that name already exists there."];
		return;
	}
	NSError *err = nil;
	if (![LibraryStore moveItemFromRel:oldRel toRel:newRel error:&err]) {
		[self showMessage:@"Couldn't move" text:err.localizedDescription ?: @"Unknown error."];
	}
	[self reload];
}

@end
