#import "ProgressStore.h"

static NSString *const kKey = @"ReadingProgress";

@implementation ProgressStore

+ (NSDictionary *)infoForComic:(NSString *)relPath {
	return [[NSUserDefaults standardUserDefaults] dictionaryForKey:kKey][relPath];
}

+ (void)saveComic:(NSString *)relPath page:(NSInteger)page total:(NSInteger)total {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *all = [[d dictionaryForKey:kKey] mutableCopy] ?: [NSMutableDictionary dictionary];
	all[relPath] = @{ @"page": @(page), @"total": @(total) };
	[d setObject:all forKey:kKey];
	[d synchronize];
}

+ (void)clearComic:(NSString *)relPath {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *all = [[d dictionaryForKey:kKey] mutableCopy];
	if (!all) return;
	[all removeObjectForKey:relPath];
	[d setObject:all forKey:kKey];
	[d synchronize];
}

@end
