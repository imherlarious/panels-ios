#import "PanelsURLProtocol.h"

#import "PanelsComic.h"
#import "WebAssets.h"

static PanelsLibrary *PanelsSharedLibrary = nil;
static NSOperationQueue *PanelsQueue = nil;

@interface PanelsReply : NSObject
@property (nonatomic, assign) NSInteger status;
@property (nonatomic, copy) NSString *type;
@property (nonatomic, strong) NSData *body;
@end

@implementation PanelsReply
@end

static PanelsReply *PanelsText(NSInteger status, NSString *text) {
    PanelsReply *reply = [[PanelsReply alloc] init];
    reply.status = status;
    reply.type = @"text/plain; charset=utf-8";
    reply.body = [text dataUsingEncoding:NSUTF8StringEncoding];
    return reply;
}

static PanelsReply *PanelsJSON(NSData *json) {
    if (json == nil) {
        return PanelsText(404, @"No such comic");
    }
    PanelsReply *reply = [[PanelsReply alloc] init];
    reply.status = 200;
    reply.type = @"application/json; charset=utf-8";
    reply.body = json;
    return reply;
}

static PanelsReply *PanelsBinary(NSData *data, NSString *type) {
    if (data.length == 0) {
        return PanelsText(404, @"That page cannot be read");
    }
    PanelsReply *reply = [[PanelsReply alloc] init];
    reply.status = 200;
    reply.type = type;
    reply.body = data;
    return reply;
}

static NSString *PanelsAssetType(NSString *name) {
    NSString *lower = [name lowercaseString];
    if ([lower hasSuffix:@".html"]) {
        return @"text/html; charset=utf-8";
    }
    if ([lower hasSuffix:@".css"]) {
        return @"text/css; charset=utf-8";
    }
    if ([lower hasSuffix:@".js"]) {
        return @"application/javascript; charset=utf-8";
    }
    if ([lower hasSuffix:@".png"]) {
        return @"image/png";
    }
    if ([lower hasSuffix:@".jpg"] || [lower hasSuffix:@".jpeg"]) {
        return @"image/jpeg";
    }
    return @"application/octet-stream";
}

static NSDictionary *PanelsQuery(NSString *query) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    if (query.length == 0) {
        return values;
    }
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange equals = [pair rangeOfString:@"="];
        NSString *name = equals.location == NSNotFound ? pair : [pair substringToIndex:equals.location];
        NSString *value = equals.location == NSNotFound ? @"" : [pair substringFromIndex:equals.location + 1];
        value = [value stringByReplacingOccurrencesOfString:@"+" withString:@" "];
        value = [value stringByRemovingPercentEncoding] ?: value;
        name = [name stringByRemovingPercentEncoding] ?: name;
        if (name.length > 0) {
            values[name] = value;
        }
    }
    return values;
}

static NSString *PanelsFormValue(NSString *body, NSString *wanted) {
    for (NSString *pair in [body componentsSeparatedByString:@"&"]) {
        NSRange equals = [pair rangeOfString:@"="];
        if (equals.location == NSNotFound) {
            continue;
        }
        NSString *name = [pair substringToIndex:equals.location];
        if (![name isEqualToString:wanted]) {
            continue;
        }
        NSString *value = [pair substringFromIndex:equals.location + 1];
        return [value stringByRemovingPercentEncoding] ?: value;
    }
    return nil;
}

static NSString *PanelsBody(NSURLRequest *request) {
    NSData *body = request.HTTPBody;
    if (body.length == 0) {
        NSInputStream *stream = request.HTTPBodyStream;
        if (stream != nil) {
            [stream open];
            NSMutableData *collected = [NSMutableData data];
            uint8_t buffer[4096];
            NSInteger got = 0;
            while ((got = [stream read:buffer maxLength:sizeof(buffer)]) > 0) {
                [collected appendBytes:buffer length:(NSUInteger)got];
            }
            [stream close];
            body = collected;
        }
    }
    if (body.length == 0) {
        return @"";
    }
    return [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: @"";
}

@implementation PanelsURLProtocol

+ (void)installWithLibrary:(PanelsLibrary *)library {
    PanelsSharedLibrary = library;
    PanelsQueue = [[NSOperationQueue alloc] init];
    PanelsQueue.maxConcurrentOperationCount = 3;
    [NSURLProtocol registerClass:[PanelsURLProtocol class]];
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [[request.URL.scheme lowercaseString] isEqualToString:@"panels"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSURLRequest *request = self.request;
    [PanelsQueue addOperationWithBlock:^{
        PanelsReply *reply = [self replyForRequest:request];
        NSURLResponse *response = [[NSHTTPURLResponse alloc]
            initWithURL:request.URL
             statusCode:reply.status
            HTTPVersion:@"HTTP/1.1"
           headerFields:@{
               @"Content-Type": reply.type ?: @"application/octet-stream",
               @"Content-Length": [NSString stringWithFormat:@"%lu",
                                   (unsigned long)reply.body.length],
               @"Cache-Control": @"no-store",
           }];
        id<NSURLProtocolClient> client = self.client;
        [client URLProtocol:self didReceiveResponse:response
         cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        if (reply.body.length > 0) {
            [client URLProtocol:self didLoadData:reply.body];
        }
        [client URLProtocolDidFinishLoading:self];
    }];
}

- (void)stopLoading {
    // The work is one read from disk; letting it finish is harmless.
}

- (PanelsReply *)staticAsset:(NSString *)name {
    if (name.length == 0 || [name rangeOfString:@".."].location != NSNotFound
        || [name rangeOfString:@"/"].location != NSNotFound) {
        return PanelsText(404, @"No such page");
    }
    NSData *data = PanelsWebAsset(name);
    if (data == nil) {
        return PanelsText(404, @"No such page");
    }
    return PanelsBinary(data, PanelsAssetType(name));
}

- (PanelsReply *)replyForRequest:(NSURLRequest *)request {
    NSURL *url = request.URL;
    NSString *path = url.path.length > 0 ? url.path : @"/";
    NSDictionary *query = PanelsQuery(url.query);
    NSString *method = request.HTTPMethod ?: @"GET";
    PanelsLibrary *library = PanelsSharedLibrary;

    if ([path isEqualToString:@"/"] || [path isEqualToString:@"/index.html"]) {
        return [self staticAsset:@"index.html"];
    }
    if ([path isEqualToString:@"/reader"] || [path isEqualToString:@"/reader.html"]) {
        return [self staticAsset:@"reader.html"];
    }
    if ([path hasPrefix:@"/static/"]) {
        return [self staticAsset:[path substringFromIndex:8]];
    }
    if ([path isEqualToString:@"/api/library"]) {
        NSInteger shelf = [query[@"shelf"] integerValue];
        return PanelsJSON([library shelfJSON:shelf dir:query[@"dir"] ?: @"" query:query[@"q"]]);
    }
    if ([path hasPrefix:@"/api/comic/"]) {
        return PanelsJSON([library comicJSON:[path substringFromIndex:11]]);
    }
    if ([path hasPrefix:@"/api/guides/"]) {
        return PanelsText(409, @"Guided view needs the computer version; this build has no panel detection.");
    }
    if ([path hasPrefix:@"/api/progress/"]) {
        NSString *identifier = [path substringFromIndex:14];
        if ([method isEqualToString:@"POST"]) {
            NSString *body = PanelsBody(request);
            NSInteger page = [PanelsFormValue(body, @"p") integerValue];
            NSInteger total = [PanelsFormValue(body, @"total") integerValue];
            NSData *saved = [library saveProgress:identifier page:page total:total];
            return saved != nil ? PanelsJSON(saved) : PanelsText(400, @"No comic given");
        }
        return PanelsJSON([library progressJSON:identifier]);
    }
    if ([path hasPrefix:@"/img/page/"]) {
        NSString *identifier = [path substringFromIndex:10];
        NSInteger page = [query[@"p"] integerValue];
        if (page < 1) {
            page = 1;
        }
        NSString *type = nil;
        NSData *data = [library pageData:identifier index:page type:&type];
        if (data == nil) {
            return PanelsText(404, @"That page is past the end of this book");
        }
        return PanelsBinary(data, type ?: @"application/octet-stream");
    }
    if ([path hasPrefix:@"/img/cover/"]) {
        NSString *identifier = [path substringFromIndex:11];
        if ([library isPDF:identifier]) {
            return PanelsText(415, @"A PDF has no cover to draw");
        }
        CGFloat width = [query[@"w"] doubleValue];
        if (width <= 0) {
            width = 220;
        }
        NSData *cover = [library coverData:identifier width:width];
        return cover != nil ? PanelsBinary(cover, @"image/jpeg")
                            : PanelsText(404, @"No cover");
    }
    if ([path hasPrefix:@"/pdf/"]) {
        NSString *identifier = [path substringFromIndex:5];
        NSString *file = [library pathForIdentifier:identifier];
        NSData *data = file != nil ? [NSData dataWithContentsOfFile:file] : nil;
        return data != nil ? PanelsBinary(data, @"application/pdf")
                           : PanelsText(404, @"No such PDF");
    }
    return PanelsText(404, @"No such page");
}

@end
