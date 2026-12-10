#import <Foundation/Foundation.h>
#import "LibraryItem.h"

typedef NS_ENUM(NSInteger, LibraryType) {
	LibraryTypeUnset = 0,
	LibraryTypeComic = 1,  // left to right
	LibraryTypeManga = 2   // right to left
};

@interface LibraryStore : NSObject
+ (NSString *)rootPath;
+ (NSString *)absolutePathForRel:(NSString *)rel;
+ (void)ensureRoot;

+ (BOOL)isListMode;
+ (void)setListMode:(BOOL)list;

// Type is stored per folder or file. A file with no type of its own inherits from its folders.
+ (LibraryType)typeForRel:(NSString *)rel;
+ (BOOL)effectiveIsManga:(NSString *)rel;
+ (void)setType:(LibraryType)type forRel:(NSString *)rel;

+ (NSArray<LibraryItem *> *)itemsInRel:(NSString *)rel;
+ (NSArray<NSString *> *)allFolderRelsUnder:(NSString *)rel depth:(int)depth;
// Case/diacritic-insensitive name search in `rel` and every folder below it.
// Items found in subfolders get "in Series > Sub" added to their subtitle.
+ (NSArray<LibraryItem *> *)itemsMatching:(NSString *)query under:(NSString *)rel;

+ (NSString *)validName:(NSString *)raw; // trimmed name, or nil if not usable
+ (BOOL)moveItemFromRel:(NSString *)oldRel toRel:(NSString *)newRel error:(NSError **)error;
+ (BOOL)deleteItemAtRel:(NSString *)rel error:(NSError **)error;
@end
