#import "LibraryStore.h"
#import "CBZArchive.h"
#import "ProgressStore.h"

static NSString *const kTypesKey = @"ItemTypes";
static NSString *const kProgressKey = @"ReadingProgress";
static NSString *const kListKey = @"ListMode";

// Rewrites the keys of a defaults dictionary after a move (neu != nil) or delete (neu == nil).
static void MigrateKeys(NSString *defaultsKey, NSString *old, NSString *neu) {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSDictionary *src = [d dictionaryForKey:defaultsKey];
	if (src.count == 0) return;
	NSMutableDictionary *out = [NSMutableDictionary dictionary];
	NSString *prefix = [old stringByAppendingString:@"/"];
	[src enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
		if ([k isEqualToString:old]) {
			if (neu) out[neu] = v;
		} else if ([k hasPrefix:prefix]) {
			if (neu) out[[neu stringByAppendingString:[k substringFromIndex:old.length]]] = v;
		} else {
			out[k] = v;
		}
	}];
	[d setObject:out forKey:defaultsKey];
	[d synchronize];
}

static BOOL IsArchiveName(NSString *n) {
	return [CBZArchive isLibraryFileName:n];
}

@implementation LibraryStore

+ (NSString *)rootPath { return @"/var/mobile/Documents/Comics"; }

+ (NSString *)absolutePathForRel:(NSString *)rel {
	return rel.length ? [[self rootPath] stringByAppendingPathComponent:rel] : [self rootPath];
}

+ (void)ensureRoot {
	[[NSFileManager defaultManager] createDirectoryAtPath:[self rootPath]
							  withIntermediateDirectories:YES attributes:nil error:NULL];
}

#pragma mark - Settings

+ (BOOL)isListMode { return [[NSUserDefaults standardUserDefaults] boolForKey:kListKey]; }

+ (void)setListMode:(BOOL)list {
	[[NSUserDefaults standardUserDefaults] setBool:list forKey:kListKey];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

+ (LibraryType)typeForRel:(NSString *)rel {
	NSNumber *n = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kTypesKey][rel];
	return n ? (LibraryType)n.integerValue : LibraryTypeUnset;
}

+ (BOOL)effectiveIsManga:(NSString *)rel {
	NSString *p = rel;
	while (p.length) {
		LibraryType t = [self typeForRel:p];
		if (t != LibraryTypeUnset) return t == LibraryTypeManga;
		p = [p stringByDeletingLastPathComponent];
	}
	return NO;
}

+ (void)setType:(LibraryType)type forRel:(NSString *)rel {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *m = [[d dictionaryForKey:kTypesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
	NSString *prefix = [rel stringByAppendingString:@"/"];
	for (NSString *k in [m allKeys]) {
		if ([k hasPrefix:prefix]) [m removeObjectForKey:k]; // volumes inside inherit the new type
	}
	if (type == LibraryTypeUnset) [m removeObjectForKey:rel]; else m[rel] = @(type);
	[d setObject:m forKey:kTypesKey];
	[d synchronize];
}

#pragma mark - Listing

+ (NSArray<LibraryItem *> *)itemsInRel:(NSString *)rel {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *dir = [self absolutePathForRel:rel];
	NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
	NSMutableArray *folders = [NSMutableArray array];
	NSMutableArray *files = [NSMutableArray array];

	for (NSString *n in names) {
		if ([n hasPrefix:@"."]) continue;
		NSString *full = [dir stringByAppendingPathComponent:n];
		BOOL isDir = NO;
		if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;
		if (!isDir && !IsArchiveName(n)) continue;

		NSString *childRel = rel.length ? [rel stringByAppendingPathComponent:n] : n;
		NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
		NSString *typeName = [self effectiveIsManga:childRel] ? @"Manga" : @"Comic";

		LibraryItem *it = [[LibraryItem alloc] init];
		it.fileName = n;
		it.relPath = childRel;
		it.isFolder = isDir;
		it.cacheKey = [NSString stringWithFormat:@"%@|%.0f|%llu", childRel,
					   [[attrs fileModificationDate] timeIntervalSince1970], [attrs fileSize]];

		if (isDir) {
			it.displayName = n;
			NSInteger count = 0;
			for (NSString *c in [fm contentsOfDirectoryAtPath:full error:NULL]) {
				if (![c hasPrefix:@"."]) count++;
			}
			it.subtitle = [NSString stringWithFormat:@"%@ · %ld %@", typeName, (long)count, count == 1 ? @"item" : @"items"];
			[folders addObject:it];
		} else {
			it.displayName = n.stringByDeletingPathExtension;
			NSDictionary *info = [ProgressStore infoForComic:childRel];
			NSInteger total = [info[@"total"] integerValue];
			NSInteger page = [info[@"page"] integerValue];
			if (info && total > 0) {
				it.progress = MIN(1.0, (CGFloat)(page + 1) / (CGFloat)total);
				it.subtitle = (page + 1 >= total)
					? [NSString stringWithFormat:@"%@ · Finished", typeName]
					: [NSString stringWithFormat:@"%@ · Page %ld of %ld", typeName, (long)page + 1, (long)total];
			} else {
				NSString *size = [NSByteCountFormatter stringFromByteCount:(long long)[attrs fileSize]
																countStyle:NSByteCountFormatterCountStyleFile];
				it.subtitle = [NSString stringWithFormat:@"%@ · %@", typeName, size];
			}
			[files addObject:it];
		}
	}

	NSComparator byName = ^NSComparisonResult(LibraryItem *a, LibraryItem *b) {
		return [a.displayName localizedStandardCompare:b.displayName];
	};
	[folders sortUsingComparator:byName];
	[files sortUsingComparator:byName];
	return [folders arrayByAddingObjectsFromArray:files];
}

+ (NSArray<NSString *> *)allFolderRelsUnder:(NSString *)rel depth:(int)depth {
	NSMutableArray *out = [NSMutableArray array];
	if (depth <= 0) return out;
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *dir = [self absolutePathForRel:rel];
	NSArray *names = [[fm contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
	for (NSString *n in names) {
		if ([n hasPrefix:@"."]) continue;
		BOOL isDir = NO;
		if (![fm fileExistsAtPath:[dir stringByAppendingPathComponent:n] isDirectory:&isDir] || !isDir) continue;
		NSString *childRel = rel.length ? [rel stringByAppendingPathComponent:n] : n;
		[out addObject:childRel];
		[out addObjectsFromArray:[self allFolderRelsUnder:childRel depth:depth - 1]];
	}
	return out;
}

+ (NSArray<LibraryItem *> *)itemsMatching:(NSString *)query under:(NSString *)rel {
	NSString *q = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (q.length == 0) return [self itemsInRel:rel];
	NSStringCompareOptions opts = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
	NSMutableArray *places = [NSMutableArray arrayWithObject:rel ?: @""];
	[places addObjectsFromArray:[self allFolderRelsUnder:rel ?: @"" depth:6]];
	NSMutableArray<LibraryItem *> *folders = [NSMutableArray array];
	NSMutableArray<LibraryItem *> *files = [NSMutableArray array];
	for (NSString *place in places) {
		for (LibraryItem *it in [self itemsInRel:place]) {
			if ([it.displayName rangeOfString:q options:opts].location == NSNotFound) continue;
			if (place.length && ![place isEqualToString:rel ?: @""]) {
				NSString *where = [place stringByReplacingOccurrencesOfString:@"/" withString:@" › "];
				it.subtitle = [NSString stringWithFormat:@"in %@ · %@", where, it.subtitle ?: @""];
			}
			[(it.isFolder ? folders : files) addObject:it];
			if (folders.count + files.count >= 300) break;
		}
	}
	NSComparator byName = ^NSComparisonResult(LibraryItem *a, LibraryItem *b) {
		return [a.displayName localizedStandardCompare:b.displayName];
	};
	[folders sortUsingComparator:byName];
	[files sortUsingComparator:byName];
	return [folders arrayByAddingObjectsFromArray:files];
}

#pragma mark - Changes

+ (NSString *)validName:(NSString *)raw {
	NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (s.length == 0 || [s hasPrefix:@"."]) return nil;
	if ([s rangeOfString:@"/"].location != NSNotFound || [s rangeOfString:@":"].location != NSNotFound) return nil;
	return s;
}

+ (BOOL)moveItemFromRel:(NSString *)oldRel toRel:(NSString *)newRel error:(NSError **)error {
	BOOL ok = [[NSFileManager defaultManager] moveItemAtPath:[self absolutePathForRel:oldRel]
													  toPath:[self absolutePathForRel:newRel] error:error];
	if (ok) {
		MigrateKeys(kTypesKey, oldRel, newRel);
		MigrateKeys(kProgressKey, oldRel, newRel);
	}
	return ok;
}

+ (BOOL)deleteItemAtRel:(NSString *)rel error:(NSError **)error {
	BOOL ok = [[NSFileManager defaultManager] removeItemAtPath:[self absolutePathForRel:rel] error:error];
	if (ok) {
		MigrateKeys(kTypesKey, rel, nil);
		MigrateKeys(kProgressKey, rel, nil);
	}
	return ok;
}

@end
