#import <Foundation/Foundation.h>

@interface LibraryItem : NSObject
@property (nonatomic, copy) NSString *fileName;     // e.g. "Vol 1.cbz" or "One Piece"
@property (nonatomic, copy) NSString *relPath;      // path relative to the Comics root
@property (nonatomic, copy) NSString *displayName;  // fileName without extension for files
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *cacheKey;     // changes when the file/folder changes
@property (nonatomic) BOOL isFolder;
@property (nonatomic) CGFloat progress;             // 0..1 for comics
@end
