#import "LibraryViewController.h"
#import "LibraryStore.h"
#import "LibraryCell.h"
#import "CoverLoader.h"
#import "CBZArchive.h"
#import "ReaderViewController.h"
#import "ProgressStore.h"
#import "Theme.h"
#import "Icons.h"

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
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyText = _rel.length
		? @"This folder is empty.\n\nGo back, then long-press a comic and choose Move to Folder."
		: [NSString stringWithFormat:@"No comics yet.\n\nCopy .cbz, .pdf, .epub or .cbt files to\n%@\nthen pull down to refresh,\nor tap + to make a folder.", [LibraryStore rootPath]];
	_emptyLabel.text = _emptyText;
	_cv.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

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
	_cv.backgroundView = _items.count ? nil : _emptyLabel;
	[_cv reloadData];
	[_refresh endRefreshing];
}

#pragma mark - Search

- (void)searchTapped {
	if (_searchBar) { [_searchBar becomeFirstResponder]; return; }
	_searchBar = [[UISearchBar alloc] init];
	_searchBar.delegate = self;
	_searchBar.placeholder = _rel.length ? @"Search this folder" : @"Search library";
	_searchBar.searchBarStyle = UISearchBarStyleMinimal;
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
	UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

#pragma mark - New folder

- (void)newFolderTapped {
	[self promptNewFolderThen:nil];
}

// Asks for a name and a type, creates the folder in the current location, then calls `then` with its rel path.
- (void)promptNewFolderThen:(void (^)(NSString *newRel))then {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:@"New Folder"
		message:@"Name the series or folder, and choose how it reads." preferredStyle:UIAlertControllerStyleAlert];
	[a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.placeholder = @"Series name";
		tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
	}];
	__weak UIAlertController *wa = a;
	void (^make)(LibraryType) = ^(LibraryType type) {
		NSString *name = [LibraryStore validName:wa.textFields.firstObject.text];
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
	};
	[a addAction:[UIAlertAction actionWithTitle:@"Create as Comic (left to right)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { make(LibraryTypeComic); }]];
	[a addAction:[UIAlertAction actionWithTitle:@"Create as Manga (right to left)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { make(LibraryTypeManga); }]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

#pragma mark - Long-press menu

- (void)longPress:(UILongPressGestureRecognizer *)g {
	if (g.state != UIGestureRecognizerStateBegan) return;
	NSIndexPath *ip = [_cv indexPathForItemAtPoint:[g locationInView:_cv]];
	if (!ip) return;
	[self showMenuForItem:_items[ip.item] fromCell:[_cv cellForItemAtIndexPath:ip]];
}

- (void)anchorPopover:(UIAlertController *)a toCell:(UIView *)cell {
	UIPopoverPresentationController *pp = a.popoverPresentationController;
	if (pp) {
		pp.sourceView = cell ?: self.view;
		pp.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
}

- (void)showMenuForItem:(LibraryItem *)item fromCell:(UIView *)cell {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:item.displayName message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	BOOL manga = [LibraryStore effectiveIsManga:item.relPath];

	[a addAction:[UIAlertAction actionWithTitle:[(manga ? @"" : @"✓ ") stringByAppendingString:@"Comic (left to right)"]
		style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[LibraryStore setType:LibraryTypeComic forRel:item.relPath]; [self reload];
		}]];
	[a addAction:[UIAlertAction actionWithTitle:[(manga ? @"✓ " : @"") stringByAppendingString:@"Manga (right to left)"]
		style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[LibraryStore setType:LibraryTypeManga forRel:item.relPath]; [self reload];
		}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Move to Folder…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[self showMoveMenuForItem:item fromCell:cell];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Rename…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[self promptRenameItem:item];
	}]];
	if (!item.isFolder) {
		[a addAction:[UIAlertAction actionWithTitle:@"Reset Progress" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[ProgressStore clearComic:item.relPath]; [self reload];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:@"Delete…" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[self confirmDeleteItem:item];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self anchorPopover:a toCell:cell];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)confirmDeleteItem:(LibraryItem *)item {
	NSString *msg = item.isFolder
		? @"This permanently deletes the folder and everything inside it."
		: @"This permanently deletes the file.";
	UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Delete “%@”?", item.displayName]
		message:msg preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		NSError *err = nil;
		if (![LibraryStore deleteItemAtRel:item.relPath error:&err]) {
			[self showMessage:@"Couldn't delete" text:err.localizedDescription ?: @"Unknown error."];
		}
		[self reload];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)promptRenameItem:(LibraryItem *)item {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename" message:nil preferredStyle:UIAlertControllerStyleAlert];
	[a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.text = item.displayName;
		tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
	}];
	__weak UIAlertController *wa = a;
	[a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		NSString *name = [LibraryStore validName:wa.textFields.firstObject.text];
		if (!name) { [self showMessage:@"Invalid name" text:@"Use a name without / or : and not starting with a dot."]; return; }
		NSString *ext = item.isFolder ? @"" : item.fileName.pathExtension;
		NSString *newFile = ext.length ? [name stringByAppendingPathExtension:ext] : name;
		NSString *parent = [item.relPath stringByDeletingLastPathComponent];
		[self performMoveFromRel:item.relPath toRel:[parent stringByAppendingPathComponent:newFile]];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

#pragma mark - Moving

- (void)showMoveMenuForItem:(LibraryItem *)item fromCell:(UIView *)cell {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Move to…" message:nil preferredStyle:UIAlertControllerStyleActionSheet];

	NSMutableArray<NSString *> *dests = [NSMutableArray array];
	if (_rel.length) [dests addObject:@""];
	NSString *own = [item.relPath stringByAppendingString:@"/"];
	for (NSString *f in [LibraryStore allFolderRelsUnder:@"" depth:4]) {
		if ([f isEqualToString:_rel]) continue;                         // already here
		if (item.isFolder && ([f isEqualToString:item.relPath] || [f hasPrefix:own])) continue; // not into itself
		[dests addObject:f];
	}
	NSUInteger shown = 0;
	for (NSString *d in dests) {
		if (shown++ >= 14) break;
		NSString *title = d.length ? [d stringByReplacingOccurrencesOfString:@"/" withString:@" › "] : @"Library (top level)";
		[a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			NSString *newRel = d.length ? [d stringByAppendingPathComponent:item.fileName] : item.fileName;
			[self performMoveFromRel:item.relPath toRel:newRel];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:@"New Folder…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[self promptNewFolderThen:^(NSString *newRel) {
			[self performMoveFromRel:item.relPath toRel:[newRel stringByAppendingPathComponent:item.fileName]];
		}];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self anchorPopover:a toCell:cell];
	[self presentViewController:a animated:YES completion:nil];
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
