#import "AppDelegate.h"

#import "BrowserViewController.h"
#import "PanelsLibrary.h"
#import "PanelsURLProtocol.h"

@implementation PanelsAppDelegate

- (BOOL)application:(UIApplication *)application
        didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    NSString *root = @"/var/mobile/Documents/Panels";
    NSFileManager *files = [NSFileManager defaultManager];
    if (![files fileExistsAtPath:root]) {
        // The books live here whether or not the Cydia package ever ran: a
        // sideloaded .app has to be able to make its own folders.
        [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
        [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"Comics"]
         withIntermediateDirectories:YES attributes:nil error:NULL];
        [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"Books"]
         withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    NSString *state = [root stringByAppendingPathComponent:@".panels"];
    PanelsLibrary *library = [[PanelsLibrary alloc] initWithRoot:root stateDir:state];
    [PanelsURLProtocol installWithLibrary:library];

    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    BrowserViewController *browser = [[BrowserViewController alloc] initWithLibrary:library];
    self.window.rootViewController = browser;
    [self.window makeKeyAndVisible];
    return YES;
}

@end
