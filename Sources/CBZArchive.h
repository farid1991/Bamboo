#import <Foundation/Foundation.h>

// Read-only page source for a comic file. (The name is historical: it now handles several formats.)
//   ZIP family : .cbz .zip .epub (image pages)      - stored + deflate, no ZIP64, no encryption
//   TAR        : .cbt .tar .tar.gz .tgz              - plain or gzip-compressed (unpacked once into the cache folder)
//   RAR        : .cbr .rar                           - RAR up to version 4, read with unarr (no RAR5, no encryption)
//   7-Zip      : .cb7 .7z                            - read with unarr (no encryption; big solid archives are refused)
//   PDF        : .pdf                                - each page is rendered to an image
// The format is detected from the file contents, so a ".cbr" that is really a ZIP also opens.
// RAR5 is not supported; those files report a clear failureReason.
@interface CBZArchive : NSObject
@property (nonatomic, readonly) NSUInteger pageCount;
// Human-readable reason when pageCount == 0.
@property (nonatomic, readonly) NSString *failureReason;
// File names the library should list (includes formats that may not open, so they are not silently hidden).
+ (BOOL)isLibraryFileName:(NSString *)name;
- (instancetype)initWithPath:(NSString *)path;
- (NSData *)dataForPageAtIndex:(NSUInteger)index; // safe to call from a background thread
@end
