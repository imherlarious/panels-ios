#import <Foundation/Foundation.h>

/// One comic's pages: a ZIP (.cbz/.zip) read here, or a folder of images.
/// RAR has no reader in the app: a .cbr reports no pages, as the device server
/// does without Cydia's `unrar`.
@interface PanelsComic : NSObject

/// The page entries of a comic, in reading order. Empty when there are none.
+ (NSArray *)pageNames:(NSString *)path;

/// One page's bytes, by the name pageNames returned.
+ (NSData *)dataForPage:(NSString *)name inComic:(NSString *)path;

/// The Content-Type a page is served as.
+ (NSString *)contentTypeForName:(NSString *)name;

/// "page 2" before "page 10", ignoring case and leading zeros.
+ (NSInteger)compareNatural:(NSString *)a to:(NSString *)b;

/// The images directly inside a folder, in reading order.
+ (NSArray *)imageFilesInFolder:(NSString *)path;

@end
