#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// The books on this iPad, the same shelf the browser version shows: the JSON
/// below is byte-compatible with what `web/src/com/panels/web/` sends, because
/// the reader in the app *is* `web/public`, unchanged.
@interface PanelsLibrary : NSObject

- (instancetype)initWithRoot:(NSString *)root stateDir:(NSString *)stateDir;

@property (nonatomic, copy, readonly) NSString *root;

/// Shelf JSON for `dir` (a relative path, "" for the top) and an optional search.
- (NSData *)shelfJSON:(NSInteger)shelf dir:(NSString *)dir query:(NSString *)query;

/// One comic: name, title, page count, progress, next and previous issue.
- (NSData *)comicJSON:(NSString *)identifier;

- (NSData *)progressJSON:(NSString *)identifier;
- (NSData *)saveProgress:(NSString *)identifier page:(NSInteger)page total:(NSInteger)total;

/// The file an id points at, or nil when the id is malformed, outside the root,
/// or no longer on the device.
- (NSString *)pathForIdentifier:(NSString *)identifier;
- (BOOL)isPDF:(NSString *)identifier;

/// Page `index`, 1-based, as the bytes Safari draws. `type` receives the
/// Content-Type; nil (and *type nil) means the page cannot be read.
- (NSData *)pageData:(NSString *)identifier index:(NSInteger)index type:(NSString **)type;

/// The first page, scaled down for the shelf grid.
- (NSData *)coverData:(NSString *)identifier width:(CGFloat)width;

@end
