#import "CBZArchive.h"
#import <zlib.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import "TarIndex.h"

// PDF pages are rendered so the longest side is about this many pixels.
static const CGFloat kPDFLongEdge = 2200.0;

typedef NS_ENUM(NSInteger, ArchiveKind) { ArchiveKindNone, ArchiveKindZip, ArchiveKindTar, ArchiveKindPDF };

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
}

+ (BOOL)isLibraryFileName:(NSString *)name {
	static NSSet *exts;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		exts = [NSSet setWithObjects:@"cbz", @"zip", @"epub", @"cbt", @"tar", @"pdf", @"cbr", @"rar", @"cb7", @"7z", nil];
	});
	return [exts containsObject:name.pathExtension.lowercaseString];
}

- (void)dealloc {
	if (_pdf) CGPDFDocumentRelease(_pdf);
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
	if (memcmp(b, "Rar!", 4) == 0) {
		_failureReason = @"This is a RAR archive (.cbr). Bamboo can't open those yet. Re-save it as .cbz (a ZIP of the pages) with Calibre, ComicRack or a similar tool.";
		return;
	}
	if (memcmp(b, "7z\xBC\xAF\x27\x1C", 6) == 0) {
		_failureReason = @"This is a 7-Zip archive (.cb7). Bamboo can't open those yet. Re-save it as .cbz (a ZIP of the pages) with Calibre, ComicRack or a similar tool.";
		return;
	}
	if (b[0] == 0x1f && b[1] == 0x8b) {
		_failureReason = @"This is a compressed (gzip) archive. Bamboo can only open uncompressed tar files. Re-save it as .cbz.";
		return;
	}
	if (n >= 512 && tar_header_valid(b)) {
		_kind = ArchiveKindTar; [self parseTar]; return;
	}
	_failureReason = @"Unrecognised file format. Bamboo opens CBZ, ZIP, EPUB, CBT/TAR and PDF.";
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
