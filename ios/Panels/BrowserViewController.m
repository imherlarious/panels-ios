#import "BrowserViewController.h"

#import <QuickLook/QuickLook.h>

@interface BrowserViewController () <QLPreviewControllerDataSource, QLPreviewControllerDelegate>
@end

@implementation BrowserViewController {
    PanelsLibrary *_library;
    UIWebView *_web;
    QLPreviewController *_preview;
    NSURL *_previewedFile;
}

- (instancetype)initWithLibrary:(PanelsLibrary *)library {
    self = [super initWithNibName:nil bundle:nil];
    if (self != nil) {
        _library = library;
    }
    return self;
}

- (void)loadView {
    UIView *view = [[UIView alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    view.backgroundColor = [UIColor blackColor];

    _web = [[UIWebView alloc] initWithFrame:view.bounds];
    _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _web.delegate = self;
    _web.backgroundColor = [UIColor blackColor];
    _web.opaque = NO;
    _web.scalesPageToFit = NO;
    _web.dataDetectorTypes = 0;
    [view addSubview:_web];

    self.view = view;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSURL *start = [NSURL URLWithString:@"panels://local/index.html"];
    [_web loadRequest:[NSURLRequest requestWithURL:start]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

// ---- the web view --------------------------------------------------------

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request
                                                 navigationType:(UIWebViewNavigationType)navigationType {
    NSString *path = request.URL.path ?: @"";
    if ([path hasPrefix:@"/pdf/"]) {
        [self openPDF:[path substringFromIndex:5]];
        return NO;
    }
    return YES;
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    // `window.open` does nothing in a UIWebView; the reader's PDF link uses it.
    // Sending the navigation through the normal load keeps the delegate above in
    // charge, so a book still opens in QuickLook instead of going nowhere.
    [webView stringByEvaluatingJavaScriptFromString:
        @"window.open = function (address) { window.location.href = address; return window; };"];
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) {
        return;
    }
    NSString *message = [NSString stringWithFormat:@"Cannot open Panels: %@", error.localizedDescription];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 40, 40)];
    label.text = message;
    label.textColor = [UIColor whiteColor];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.tag = 9001;
    [[self.view viewWithTag:9001] removeFromSuperview];
    [self.view addSubview:label];
}

// ---- PDFs ----------------------------------------------------------------

- (void)openPDF:(NSString *)identifier {
    NSString *file = [_library pathForIdentifier:identifier];
    if (file == nil) {
        return;
    }
    _previewedFile = [NSURL fileURLWithPath:file];
    _preview = [[QLPreviewController alloc] init];
    _preview.dataSource = self;
    _preview.delegate = self;
    [self presentViewController:_preview animated:YES completion:NULL];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller {
    return _previewedFile != nil ? 1 : 0;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller
                    previewItemAtIndex:(NSInteger)index {
    return _previewedFile;
}

- (void)previewControllerDidDismiss:(QLPreviewController *)controller {
    _preview = nil;
    _previewedFile = nil;
}

@end
