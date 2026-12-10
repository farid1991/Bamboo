#import "CoverLoader.h"
#import "CBZArchive.h"
#import "LibraryStore.h"
#import <ImageIO/ImageIO.h>
#import <CommonCrypto/CommonDigest.h>

static const CGFloat kCoverMaxPixel = 520.0;

static NSCache *MemCache(void) {
	static NSCache *c;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ c = [[NSCache alloc] init]; c.countLimit = 60; });
	return c;
}

static dispatch_queue_t CoverQueue(void) {
	static dispatch_queue_t q;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ q = dispatch_queue_create("comicreader.covers", DISPATCH_QUEUE_SERIAL); });
	return q;
}

static UIImage *Thumbnail(NSData *data, CGFloat maxPixel) {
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

static NSString *MD5Hex(NSString *s) {
	const char *c = s.UTF8String;
	unsigned char d[CC_MD5_DIGEST_LENGTH];
	CC_MD5(c, (CC_LONG)strlen(c), d);
	NSMutableString *out = [NSMutableString string];
	for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", d[i]];
	return out;
}

static NSString *FirstArchiveIn(NSString *dir, int depth) {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [[fm contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
	NSMutableArray *subdirs = [NSMutableArray array];
	for (NSString *n in names) {
		if ([n hasPrefix:@"."]) continue;
		NSString *full = [dir stringByAppendingPathComponent:n];
		BOOL isDir = NO;
		if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;
		if (isDir) { [subdirs addObject:full]; continue; }
		if ([CBZArchive isLibraryFileName:n]) return full;
	}
	if (depth > 0) {
		for (NSString *sub in subdirs) {
			NSString *r = FirstArchiveIn(sub, depth - 1);
			if (r) return r;
		}
	}
	return nil;
}

@implementation CoverLoader

+ (UIImage *)cachedCoverForItem:(LibraryItem *)item {
	return [MemCache() objectForKey:item.cacheKey];
}

+ (void)loadCoverForItem:(LibraryItem *)item completion:(void (^)(UIImage *))completion {
	NSString *key = item.cacheKey;
	NSString *abs = [LibraryStore absolutePathForRel:item.relPath];
	BOOL folder = item.isFolder;

	dispatch_async(CoverQueue(), ^{
		UIImage *result = [MemCache() objectForKey:key];
		if (!result) {
			@autoreleasepool {
				NSString *diskDir = [[LibraryStore rootPath] stringByAppendingPathComponent:@".covers"];
				NSString *diskFile = [diskDir stringByAppendingPathComponent:[MD5Hex(key) stringByAppendingString:@".jpg"]];

				NSData *cached = [NSData dataWithContentsOfFile:diskFile];
				if (cached) result = Thumbnail(cached, kCoverMaxPixel);

				if (!result) {
					NSString *archivePath = folder ? FirstArchiveIn(abs, 3) : abs;
					if (archivePath) {
						CBZArchive *arc = [[CBZArchive alloc] initWithPath:archivePath];
						NSData *page = arc.pageCount ? [arc dataForPageAtIndex:0] : nil;
						if (page) result = Thumbnail(page, kCoverMaxPixel);
						if (result) {
							NSData *jpg = UIImageJPEGRepresentation(result, 0.8);
							[[NSFileManager defaultManager] createDirectoryAtPath:diskDir withIntermediateDirectories:YES attributes:nil error:NULL];
							[jpg writeToFile:diskFile atomically:YES];
						}
					}
				}
				if (result) [MemCache() setObject:result forKey:key];
			}
		}
		dispatch_async(dispatch_get_main_queue(), ^{ completion(result); });
	});
}

@end
