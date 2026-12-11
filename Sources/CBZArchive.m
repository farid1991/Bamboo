#import "CBZArchive.h"
#import <zlib.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import "TarIndex.h"
#import <CommonCrypto/CommonDigest.h>
#import "unarr.h" // ThirdParty/unarr (RAR reading)

// PDF pages are rendered so the longest side is about this many pixels.
static const CGFloat kPDFLongEdge = 2200.0;

typedef NS_ENUM(NSInteger, ArchiveKind) { ArchiveKindNone, ArchiveKindZip, ArchiveKindTar, ArchiveKindPDF, ArchiveKindUnarr };

static inline uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static inline uint32_t rd32(const uint8_t *p) {
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

@implementation CBZArchive {
	NSData *_data;
	NSArray<NSDictionary *> *_entries;
	ArchiveKind _kind;
	CGPDFDocumentRef _pdf;
	NSUInteger _pdfPages;
	NSString *_failureReason;
	// RAR: unarr reads straight from the memory-mapped file (_data). It is not thread safe, and
	// pages are decoded on background threads, so every use of _ar goes through _arLock. Used for RAR and 7z.
	ar_stream *_arStream;
	ar_archive *_ar;
	NSLock *_arLock;
	// 7z: pages are unpacked once, in order, into a cache folder (see -cachedPageAtIndex:).
	NSString *_sourcePath;
	NSString *_cacheDir;
	NSLock *_extractLock;
}

+ (BOOL)isLibraryFileName:(NSString *)name {
	static NSSet *exts;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		exts = [NSSet setWithObjects:@"cbz", @"zip", @"epub", @"cbt", @"tar", @"pdf", @"cbr", @"rar", @"cb7", @"7z", @"tgz", @"gz", nil];
	});
	return [exts containsObject:name.pathExtension.lowercaseString];
}

- (void)dealloc {
	if (_pdf) CGPDFDocumentRelease(_pdf);
	if (_ar) ar_close_archive(_ar);
	if (_arStream) ar_close(_arStream);
}

+ (BOOL)isPageName:(NSString *)name {
	if ([name hasSuffix:@"/"]) return NO;
	if ([name hasPrefix:@"__MACOSX"] || [name rangeOfString:@"/__MACOSX/"].location != NSNotFound) return NO;
	if ([name.lastPathComponent hasPrefix:@"."]) return NO;
	static NSSet *exts;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		exts = [NSSet setWithObjects:@"jpg", @"jpeg", @"png", @"gif", @"bmp", @"tif", @"tiff", nil];
	});
	return [exts containsObject:name.pathExtension.lowercaseString];
}

- (instancetype)initWithPath:(NSString *)path {
	self = [super init];
	if (self) {
		_entries = @[];
		_sourcePath = path;
		_data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
		if (!_data) {
			_failureReason = @"The file could not be read.";
		} else {
			[self detectAndParseAtPath:path];
		}
		if (self.pageCount == 0 && !_failureReason) {
			_failureReason = @"No readable pages found. Pages must be JPEG, PNG, GIF, BMP or TIFF (iOS 10 can't show WebP).";
		}
	}
	return self;
}

- (NSUInteger)pageCount { return _kind == ArchiveKindPDF ? _pdfPages : _entries.count; }
- (NSString *)failureReason { return _failureReason; }

#pragma mark - Format detection

- (void)detectAndParseAtPath:(NSString *)path {
	const uint8_t *b = _data.bytes;
	NSUInteger n = _data.length;
	if (n < 8) { _failureReason = @"The file is empty or too small."; return; }

	if (b[0] == 'P' && b[1] == 'K') {
		_kind = ArchiveKindZip; [self parse]; return;
	}
	NSUInteger scan = MIN(n - 4, (NSUInteger)1024);
	for (NSUInteger i = 0; i <= scan; i++) {
		if (b[i] == '%' && b[i+1] == 'P' && b[i+2] == 'D' && b[i+3] == 'F') {
			_kind = ArchiveKindPDF; [self setupPDFAtPath:path]; return;
		}
	}
	static const uint8_t kRarMagic[6] = { 'R', 'a', 'r', '!', 0x1A, 0x07 };
	if (memcmp(b, kRarMagic, sizeof(kRarMagic)) == 0) {
		if (n > 6 && b[6] == 0x01) { // 0x00 = RAR 1.5-4, 0x01 = RAR5
			_failureReason = @"This is a RAR5 archive, and Bamboo can't open RAR5. Convert it to RAR4, or to another supported format such as CBZ.";
			return;
		}
		_kind = ArchiveKindUnarr; [self parseUnarrSevenZip:NO]; return;
	}
	static const uint8_t k7zMagic[6] = { '7', 'z', 0xBC, 0xAF, 0x27, 0x1C };
	if (memcmp(b, k7zMagic, sizeof(k7zMagic)) == 0) {
		_kind = ArchiveKindUnarr; [self parseUnarrSevenZip:YES]; return;
	}
	if (b[0] == 0x1f && b[1] == 0x8b) { // gzip: only a gzip-compressed tar (.tar.gz, .tgz, .cbt) is usable
		[self parseGzipTar];
		return;
	}
	if (n >= 512 && tar_header_valid(b)) {
		_kind = ArchiveKindTar; [self parseTar]; return;
	}
	_failureReason = @"Unrecognised file format. Bamboo opens CBZ, ZIP, EPUB, CBT/TAR (also gzip-compressed), RAR, 7z and PDF.";
}

#pragma mark - TAR

static void TarCollect(void *ctx, const char *cname, uint64_t off, uint64_t size) {
	NSMutableArray *list = (__bridge NSMutableArray *)ctx;
	NSString *name = [NSString stringWithUTF8String:cname];
	if (!name) name = [[NSString alloc] initWithBytes:cname length:strlen(cname) encoding:NSISOLatin1StringEncoding];
	if (!name || ![CBZArchive isPageName:name]) return;
	[list addObject:@{ @"name": name, @"off": @(off), @"uncomp": @(size) }];
}

- (void)parseTar {
	NSMutableArray *tmp = [NSMutableArray array];
	tar_parse(_data.bytes, _data.length, TarCollect, (__bridge void *)tmp);
	[tmp sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
		return [x[@"name"] localizedStandardCompare:y[@"name"]];
	}];
	_entries = tmp;
}

#pragma mark - RAR

- (void)parseUnarrSevenZip:(BOOL)sevenZip {
	NSString *what = sevenZip ? @"7-Zip" : @"RAR";
	_arStream = ar_open_memory(_data.bytes, _data.length);
	if (!_arStream) {
		_failureReason = [NSString stringWithFormat:@"The %@ archive could not be opened.", what];
		return;
	}
	_ar = sevenZip ? ar_open_7z_archive(_arStream) : ar_open_rar_archive(_arStream);
	if (!_ar) {
		_failureReason = [NSString stringWithFormat:@"This %@ archive could not be read. It may be damaged, encrypted, or use a format Bamboo doesn't support.", what];
		return;
	}
	NSMutableArray *tmp = [NSMutableArray array];
	unsigned long long total = 0;
	while (ar_parse_entry(_ar)) {
		total += (unsigned long long)ar_entry_get_size(_ar);
		const char *cname = ar_entry_get_name(_ar);
		if (!cname) continue;
		NSString *name = [NSString stringWithUTF8String:cname];
		if (!name) name = [[NSString alloc] initWithBytes:cname length:strlen(cname) encoding:NSISOLatin1StringEncoding];
		if (!name || ![CBZArchive isPageName:name]) continue;
		[tmp addObject:@{ @"name": name,
						  @"off": @((long long)ar_entry_get_offset(_ar)),
						  @"uncomp": @((unsigned long long)ar_entry_get_size(_ar)) }];
	}
	// A solid 7z archive is typically unpacked into one memory buffer, so refuse archives that would
	// not fit comfortably. (unarr can't tell us whether an archive is solid, so this is a rough limit.)
	if (sevenZip) {
		unsigned long long limit = [NSProcessInfo processInfo].physicalMemory / 3;
		if (total > limit) {
			_failureReason = [NSString stringWithFormat:@"This 7-Zip archive unpacks to about %llu MB, which is too much for this device. Convert it to CBZ.", total / (1024ULL * 1024ULL)];
			return;
		}
	}
	[tmp sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
		return [x[@"name"] localizedStandardCompare:y[@"name"]];
	}];
	_entries = tmp;
	_arLock = [[NSLock alloc] init];
	if (sevenZip) {
		_extractLock = [[NSLock alloc] init];
		_cacheDir = [self sevenZipCacheDirectory];
	}
}

- (NSData *)unarrDataForEntry:(NSDictionary *)e {
	NSUInteger size = [e[@"uncomp"] unsignedIntegerValue];
	if (size == 0 || size > 128u * 1024u * 1024u) return nil; // pages are images; refuse absurd sizes
	NSMutableData *out = [NSMutableData dataWithLength:size];
	if (!out) return nil;
	[_arLock lock];
	// Solid archives (RAR or 7z) have to be decoded from the start, so a page late in a big solid
	// archive can take a while.
	BOOL ok = ar_parse_entry_at(_ar, [e[@"off"] longLongValue])
		&& ar_entry_get_size(_ar) == size
		&& ar_entry_uncompress(_ar, out.mutableBytes, size);
	[_arLock unlock];
	return ok ? out : nil;
}

#pragma mark - gzip tar

// gzip can't be seeked, so a compressed tar is unpacked once into the cache folder and the plain tar
// is then memory-mapped and read like any other .cbt. The two most recently used ones are kept.
static const unsigned long long kMaxGunzipBytes = 2ULL * 1024 * 1024 * 1024;

- (NSString *)gzipCacheFolder {
	NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *base = dirs.count ? dirs[0] : NSTemporaryDirectory();
	return [base stringByAppendingPathComponent:@"BambooTgz"];
}

// Named after the file's path, size and modification date, so a changed file gets a new unpacked copy.
- (NSString *)gzipCacheKey {
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:_sourcePath error:NULL];
	NSString *seed = [NSString stringWithFormat:@"%@|%llu|%.0f", _sourcePath, (unsigned long long)_data.length,
					  [[attrs fileModificationDate] timeIntervalSince1970]];
	const char *c = seed.UTF8String;
	unsigned char md[CC_MD5_DIGEST_LENGTH];
	CC_MD5(c, (CC_LONG)strlen(c), md);
	NSMutableString *key = [NSMutableString stringWithCapacity:2 * CC_MD5_DIGEST_LENGTH];
	for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [key appendFormat:@"%02x", md[i]];
	return key;
}

- (void)parseGzipTar {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *tarPath = [[self gzipCacheFolder] stringByAppendingPathComponent:[[self gzipCacheKey] stringByAppendingString:@".tar"]];
	if ([fm fileExistsAtPath:tarPath]) {
		[fm setAttributes:@{ NSFileModificationDate: [NSDate date] } ofItemAtPath:tarPath error:NULL]; // mark as recently used
	} else {
		if (![self gunzipFile:_sourcePath toPath:tarPath]) {
			_failureReason = @"This compressed archive could not be unpacked. It may be damaged, or the device may be out of space.";
			return;
		}
		[self pruneGzipCacheKeeping:tarPath];
	}
	NSData *tar = [NSData dataWithContentsOfFile:tarPath options:NSDataReadingMappedIfSafe error:NULL];
	if (tar.length < 512 || !tar_header_valid(tar.bytes)) {
		_failureReason = @"This gzip file doesn't contain a tar archive. Bamboo can only open gzip-compressed tar files (.tar.gz, .tgz).";
		[fm removeItemAtPath:tarPath error:NULL];
		return;
	}
	_data = tar; // from here on it is an ordinary tar
	_kind = ArchiveKindTar;
	[self parseTar];
}

- (BOOL)gunzipFile:(NSString *)src toPath:(NSString *)dest {
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm createDirectoryAtPath:[dest stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL]) return NO;
	// Unique temp name: the library's cover loader and the reader may unpack the same file at once.
	NSString *tmp = [NSString stringWithFormat:@"%@.%p.tmp", dest, self];
	gzFile gz = gzopen(src.fileSystemRepresentation, "rb");
	if (!gz) return NO;
	FILE *out = fopen(tmp.fileSystemRepresentation, "wb");
	if (!out) { gzclose(gz); return NO; }
	const unsigned kChunk = 256 * 1024;
	void *buf = malloc(kChunk);
	BOOL ok = (buf != NULL);
	unsigned long long total = 0;
	while (ok) {
		int n = gzread(gz, buf, kChunk);
		if (n < 0) { ok = NO; break; }
		if (n == 0) break;
		total += (unsigned long long)n;
		if (total > kMaxGunzipBytes || fwrite(buf, 1, (size_t)n, out) != (size_t)n) ok = NO;
	}
	free(buf);
	if (ok) { // a truncated file ends early with an error code instead of a negative return
		int code = Z_OK;
		gzerror(gz, &code);
		if (code != Z_OK && code != Z_STREAM_END) ok = NO;
	}
	gzclose(gz);
	if (fclose(out) != 0) ok = NO;
	if (ok) ok = (rename(tmp.fileSystemRepresentation, dest.fileSystemRepresentation) == 0);
	if (!ok) [fm removeItemAtPath:tmp error:NULL];
	return ok;
}

- (void)pruneGzipCacheKeeping:(NSString *)keep {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *folder = [keep stringByDeletingLastPathComponent];
	NSMutableArray *tars = [NSMutableArray array];
	NSDate *now = [NSDate date];
	for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
		NSString *full = [folder stringByAppendingPathComponent:name];
		NSDate *d = [[fm attributesOfItemAtPath:full error:NULL] fileModificationDate] ?: [NSDate distantPast];
		if ([name hasSuffix:@".tmp"]) { // left over from an interrupted unpack
			if ([now timeIntervalSinceDate:d] > 3600) [fm removeItemAtPath:full error:NULL];
			continue;
		}
		[tars addObject:@{ @"path": full, @"date": d }];
	}
	[tars sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
		return [y[@"date"] compare:x[@"date"]]; // newest first
	}];
	for (NSUInteger i = 2; i < tars.count; i++) {
		if (![tars[i][@"path"] isEqualToString:keep]) [fm removeItemAtPath:tars[i][@"path"] error:NULL];
	}
}

#pragma mark - 7z page cache

// A folder named after the file's path, size and modification date, so a changed file gets a new one.
- (NSString *)sevenZipCacheDirectory {
	if (!_sourcePath) return nil;
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:_sourcePath error:NULL];
	NSString *seed = [NSString stringWithFormat:@"%@|%llu|%.0f", _sourcePath, (unsigned long long)_data.length,
					  [[attrs fileModificationDate] timeIntervalSince1970]];
	const char *c = seed.UTF8String;
	unsigned char md[CC_MD5_DIGEST_LENGTH];
	CC_MD5(c, (CC_LONG)strlen(c), md);
	NSMutableString *key = [NSMutableString stringWithCapacity:2 * CC_MD5_DIGEST_LENGTH];
	for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [key appendFormat:@"%02x", md[i]];
	NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *base = dirs.count ? dirs[0] : NSTemporaryDirectory();
	return [[base stringByAppendingPathComponent:@"Bamboo7z"] stringByAppendingPathComponent:key];
}

- (NSString *)cachedFilePathForIndex:(NSUInteger)index {
	return [_cacheDir stringByAppendingPathComponent:[NSString stringWithFormat:@"p%05lu", (unsigned long)index]];
}

- (NSData *)cachedPageAtIndex:(NSUInteger)index {
	return [NSData dataWithContentsOfFile:[self cachedFilePathForIndex:index] options:NSDataReadingMappedIfSafe error:NULL];
}

- (BOOL)cacheIsComplete {
	BOOL isDir = NO;
	return [[NSFileManager defaultManager] fileExistsAtPath:_cacheDir isDirectory:&isDir] && isDir;
}

// Unpacks every page into <cache>.tmp, then renames it to <cache>, so a half-finished unpack is never used.
- (BOOL)unpackAllToCache {
	[_extractLock lock];
	BOOL ok = [self cacheIsComplete] || [self unpackAllToCacheLocked];
	[_extractLock unlock];
	return ok;
}

- (BOOL)unpackAllToCacheLocked {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *tmpDir = [_cacheDir stringByAppendingString:@".tmp"];
	[fm removeItemAtPath:tmpDir error:NULL];
	if (![fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL]) return NO;
#ifdef DEBUG
	CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
#endif
	// archive entry offset -> page index
	NSMutableDictionary *byOffset = [NSMutableDictionary dictionaryWithCapacity:_entries.count];
	for (NSUInteger i = 0; i < _entries.count; i++) byOffset[_entries[i][@"off"]] = @(i);

	NSUInteger written = 0;
	BOOL ok = YES;
	[_arLock lock];
	BOOL more = ar_parse_entry_at(_ar, 0); // offset 0 restarts at the first entry
	while (more) {
		NSNumber *idx = byOffset[@((long long)ar_entry_get_offset(_ar))];
		if (idx) {
			@autoreleasepool {
				size_t size = ar_entry_get_size(_ar);
				NSMutableData *buf = (size > 0 && size <= 128u * 1024u * 1024u) ? [NSMutableData dataWithLength:size] : nil;
				NSString *dest = [tmpDir stringByAppendingPathComponent:[NSString stringWithFormat:@"p%05lu", (unsigned long)idx.unsignedIntegerValue]];
				if (!buf || !ar_entry_uncompress(_ar, buf.mutableBytes, size) || ![buf writeToFile:dest atomically:NO]) ok = NO;
				else written++;
			}
			if (!ok) break;
		}
		more = ar_parse_entry(_ar);
	}
	[_arLock unlock];

	if (!ok || written != _entries.count) {
		[fm removeItemAtPath:tmpDir error:NULL];
		return NO;
	}
	if (![fm moveItemAtPath:tmpDir toPath:_cacheDir error:NULL]) { // another instance finished first
		[fm removeItemAtPath:tmpDir error:NULL];
		return [self cacheIsComplete];
	}
#ifdef DEBUG
	NSLog(@"[Bamboo] 7z unpacked %lu pages to cache in %.2fs", (unsigned long)written, CFAbsoluteTimeGetCurrent() - t0);
#endif
	[self pruneSevenZipCache];
	return YES;
}

// Keeps the two most recently used unpacked archives; older ones are deleted.
- (void)pruneSevenZipCache {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *parent = [_cacheDir stringByDeletingLastPathComponent];
	NSMutableArray *dirs = [NSMutableArray array];
	for (NSString *name in [fm contentsOfDirectoryAtPath:parent error:NULL]) {
		if ([name hasSuffix:@".tmp"]) continue;
		NSString *full = [parent stringByAppendingPathComponent:name];
		NSDate *d = [[fm attributesOfItemAtPath:full error:NULL] fileModificationDate] ?: [NSDate distantPast];
		[dirs addObject:@{ @"path": full, @"date": d }];
	}
	[dirs sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
		return [y[@"date"] compare:x[@"date"]]; // newest first
	}];
	for (NSUInteger i = 2; i < dirs.count; i++) {
		if (![dirs[i][@"path"] isEqualToString:_cacheDir]) [fm removeItemAtPath:dirs[i][@"path"] error:NULL];
	}
}

#pragma mark - PDF

- (void)setupPDFAtPath:(NSString *)path {
	_pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path]);
	if (!_pdf) { _failureReason = @"This PDF could not be opened."; return; }
	if (!CGPDFDocumentIsUnlocked(_pdf) && !CGPDFDocumentUnlockWithPassword(_pdf, "")) {
		CGPDFDocumentRelease(_pdf);
		_pdf = NULL;
		_failureReason = @"This PDF is password protected.";
		return;
	}
	_pdfPages = CGPDFDocumentGetNumberOfPages(_pdf);
}

- (NSData *)renderPDFPageAtIndex:(NSUInteger)index {
	@synchronized (self) {
		CGPDFPageRef page = _pdf ? CGPDFDocumentGetPage(_pdf, index + 1) : NULL;
		if (!page) return nil;
		CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
		int rot = CGPDFPageGetRotationAngle(page);
		CGFloat w = box.size.width, h = box.size.height;
		if (rot == 90 || rot == 270 || rot == -90) { CGFloat t = w; w = h; h = t; }
		if (w < 1 || h < 1) return nil;
		CGFloat scale = MIN(kPDFLongEdge / MAX(w, h), 4.0);
		size_t pw = (size_t)ceil(w * scale), ph = (size_t)ceil(h * scale);

		CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
		CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, 0, cs, kCGImageAlphaNoneSkipLast);
		CGColorSpaceRelease(cs);
		if (!ctx) return nil;
		CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
		CGContextFillRect(ctx, CGRectMake(0, 0, pw, ph));
		CGContextConcatCTM(ctx, CGPDFPageGetDrawingTransform(page, kCGPDFCropBox, CGRectMake(0, 0, pw, ph), 0, true));
		CGContextDrawPDFPage(ctx, page);
		CGImageRef img = CGBitmapContextCreateImage(ctx);
		CGContextRelease(ctx);
		if (!img) return nil;

		NSMutableData *out = [NSMutableData data];
		CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, CFSTR("public.jpeg"), 1, NULL);
		BOOL ok = NO;
		if (dst) {
			NSDictionary *props = @{ (__bridge id)kCGImageDestinationLossyCompressionQuality: @0.85 };
			CGImageDestinationAddImage(dst, img, (__bridge CFDictionaryRef)props);
			ok = CGImageDestinationFinalize(dst);
			CFRelease(dst);
		}
		CGImageRelease(img);
		return ok ? out : nil;
	}
}

- (void)parse {
	const uint8_t *b = _data.bytes;
	NSUInteger n = _data.length;
	if (n < 22) return;

	// Find End Of Central Directory record.
	NSInteger eocd = -1;
	NSInteger minPos = n > 65557 ? (NSInteger)(n - 65557) : 0;
	for (NSInteger i = (NSInteger)n - 22; i >= minPos; i--) {
		if (rd32(b + i) == 0x06054b50) { eocd = i; break; }
	}
	if (eocd < 0) return;

	NSUInteger count = rd16(b + eocd + 10);
	NSUInteger p = rd32(b + eocd + 16);
	NSMutableArray *tmp = [NSMutableArray array];

	for (NSUInteger k = 0; k < count; k++) {
		if (p + 46 > n || rd32(b + p) != 0x02014b50) break;
		uint16_t method = rd16(b + p + 10);
		uint32_t comp = rd32(b + p + 20);
		uint32_t uncomp = rd32(b + p + 24);
		uint16_t nameLen = rd16(b + p + 28);
		uint16_t extraLen = rd16(b + p + 30);
		uint16_t commentLen = rd16(b + p + 32);
		uint32_t localOff = rd32(b + p + 42);
		if (p + 46 + nameLen > n) break;

		NSString *name = [[NSString alloc] initWithBytes:b + p + 46 length:nameLen encoding:NSUTF8StringEncoding];
		if (!name) name = [[NSString alloc] initWithBytes:b + p + 46 length:nameLen encoding:NSISOLatin1StringEncoding];
		p += 46 + nameLen + extraLen + commentLen;

		if (!name || ![CBZArchive isPageName:name]) continue;
		[tmp addObject:@{ @"name": name, @"method": @(method), @"comp": @(comp),
						  @"uncomp": @(uncomp), @"off": @(localOff) }];
	}

	[tmp sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
		return [x[@"name"] localizedStandardCompare:y[@"name"]];
	}];
	_entries = tmp;
}

- (NSData *)dataForPageAtIndex:(NSUInteger)index {
	if (_kind == ArchiveKindPDF) return [self renderPDFPageAtIndex:index];
	if (index >= _entries.count) return nil;
	NSDictionary *e = _entries[index];
	if (_kind == ArchiveKindUnarr) {
		if (_cacheDir) {
			// 7z is solid, so asking for page N decodes everything before it every time. Unpack all
			// pages once, in order (cheap), and serve them from disk. Page 1 (covers) stays a direct
			// decode, so scanning the library never unpacks whole archives.
			NSData *cached = [self cachedPageAtIndex:index];
			if (cached) return cached;
			if (index > 0 && [self unpackAllToCache]) {
				cached = [self cachedPageAtIndex:index];
				if (cached) return cached;
			}
		}
		return [self unarrDataForEntry:e];
	}
	if (_kind == ArchiveKindTar) {
		NSUInteger off = [e[@"off"] unsignedIntegerValue], len = [e[@"uncomp"] unsignedIntegerValue];
		if (off > _data.length || len > _data.length - off) return nil;
		return [NSData dataWithBytes:(const uint8_t *)_data.bytes + off length:len];
	}
	const uint8_t *b = _data.bytes;
	NSUInteger n = _data.length;

	NSUInteger lo = [e[@"off"] unsignedIntegerValue];
	NSUInteger comp = [e[@"comp"] unsignedIntegerValue];
	NSUInteger uncomp = [e[@"uncomp"] unsignedIntegerValue];
	NSUInteger method = [e[@"method"] unsignedIntegerValue];

	if (lo + 30 > n || rd32(b + lo) != 0x04034b50) return nil;
	NSUInteger start = lo + 30 + rd16(b + lo + 26) + rd16(b + lo + 28);
	if (start + comp > n) return nil;

	if (method == 0) {
		return [NSData dataWithBytes:b + start length:comp];
	}
	if (method != 8) return nil;

	NSMutableData *out = [NSMutableData dataWithLength:uncomp];
	z_stream s;
	memset(&s, 0, sizeof(s));
	if (inflateInit2(&s, -MAX_WBITS) != Z_OK) return nil;
	s.next_in = (Bytef *)(b + start);
	s.avail_in = (uInt)comp;
	s.next_out = (Bytef *)out.mutableBytes;
	s.avail_out = (uInt)uncomp;
	int r = inflate(&s, Z_FINISH);
	inflateEnd(&s);
	return (r == Z_STREAM_END) ? out : nil;
}

@end
