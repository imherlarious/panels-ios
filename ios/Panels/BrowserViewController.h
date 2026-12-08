#import <UIKit/UIKit.h>

#import "PanelsLibrary.h"

/// The whole app: one full-screen web view showing the same client the browser
/// version ships, with `panels://local/...` answered inside the process, and
/// PDFs handed to QuickLook.
@interface BrowserViewController : UIViewController <UIWebViewDelegate>

- (instancetype)initWithLibrary:(PanelsLibrary *)library;

@end
