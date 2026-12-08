#import <Foundation/Foundation.h>

#import "PanelsLibrary.h"

/// Answers `panels://local/...` inside the app: the web client out of the
/// embedded table, and the same JSON and page bytes the device server sends.
/// Nothing listens on a port, so the app works with no server and no network.
@interface PanelsURLProtocol : NSURLProtocol

+ (void)installWithLibrary:(PanelsLibrary *)library;

@end
