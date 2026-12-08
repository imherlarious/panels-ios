#import "PanelsLibrary.h"

#import <ImageIO/ImageIO.h>
#import <UIKit/UIKit.h>

#import "PanelsComic.h"

// The shelf rules are the tablet's own (app/src/com/panels/reader/core/): a
// comic is a .cbz/.zip/.cbr/.rar or a folder of images, a book is a .pdf, and a
// folder with nothing but images in it is itself a comic.

static const NSInteger PanelsShelfComics = 0;
static const NSInteger PanelsShelfBooks = 1;
static const NSInteger PanelsMaxDepth = 12;
static const NSInteger PanelsRecentLimit = 6;
static NSString *const PanelsProgressHeader = @"panels-web-progress 1";

@interface PanelsItem : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *rel;
@property (nonatomic, assign) BOOL folder;
@end

@implementation PanelsItem
@end

static BOOL PanelsShelfAccepts(NSInteger shelf, NSString *name) {
    NSString *lower = [name lowercaseString];
    if (shelf == PanelsShelfBooks) {
        return [lower hasSuffix:@".pdf"];
    }
    return [lower hasSuffix:@".cbz"] || [lower hasSuffix:@".zip"]
        || [lower hasSuffix:@".cbr"] || [lower hasSuffix:@".rar"];
}

static NSInteger PanelsShelfOf(NSString *name) {
    return [[name lowercaseString] hasSuffix:@".pdf"] ? PanelsShelfBooks : PanelsShelfComics;
}

static BOOL PanelsVisibleName(NSString *name) {
    if (name.length == 0 || [name hasPrefix:@"."]) {
        return NO;
    }
    return ![name isEqualToString:@"LOST.DIR"] && ![name isEqualToString:@"Android"];
}

static NSString *PanelsTitle(NSString *name, BOOL folder) {
    NSString *title = name;
    if (!folder) {
        NSRange dot = [title rangeOfString:@"." options:NSBackwardsSearch];
        if (dot.location != NSNotFound && dot.location > 0) {
            title = [title substringToIndex:dot.location];
        }
    }
    title = [title stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    title = [title stringByReplacingOccurrencesOfString:@"." withString:@" "];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [title componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (word.length > 0) {
            [words addObject:word];
        }
    }
    NSString *joined = [words componentsJoinedByString:@" "];
    return joined.length > 0 ? joined : name;
}

static NSString *PanelsEncodeIdentifier(NSString *rel) {
    NSData *data = [rel dataUsingEncoding:NSUTF8StringEncoding];
    NSString *encoded = [data base64EncodedStringWithOptions:0];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    while ([encoded hasSuffix:@"="]) {
        encoded = [encoded substringToIndex:encoded.length - 1];
    }
    return encoded;
}

static NSString *PanelsDecodeIdentifier(NSString *identifier) {
    if (identifier.length == 0) {
        return @"";
    }
    NSMutableString *encoded = [identifier mutableCopy];
    [encoded replaceOccurrencesOfString:@"-" withString:@"+" options:0
                                  range:NSMakeRange(0, encoded.length)];
    [encoded replaceOccurrencesOfString:@"_" withString:@"/" options:0
                                  range:NSMakeRange(0, encoded.length)];
    while (encoded.length % 4 != 0) {
        [encoded appendString:@"="];
    }
    NSData *data = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    if (data == nil) {
        return nil;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSString *PanelsParentOf(NSString *rel) {
    NSRange slash = [rel rangeOfString:@"/" options:NSBackwardsSearch];
    return slash.location == NSNotFound ? @"" : [rel substringToIndex:slash.location];
}

static NSString *PanelsLeafOf(NSString *rel) {
    return [rel lastPathComponent];
}

static NSString *PanelsJoin(NSString *dir, NSString *name) {
    return dir.length == 0 ? name : [NSString stringWithFormat:@"%@/%@", dir, name];
}

static NSData *PanelsThumbnail(NSData *data, CGFloat width) {
    if (data.length == 0 || width <= 0) {
        return data;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (source == NULL) {
        return data;
    }
    NSDictionary *options = @{
        (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @((NSUInteger)width),
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(
        source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (image == NULL) {
        return data;
    }
    UIImage *thumbnail = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    NSData *jpeg = UIImageJPEGRepresentation(thumbnail, 0.85);
    return jpeg.length > 0 ? jpeg : data;
}

@implementation PanelsLibrary {
    NSString *_root;
    NSString *_stateDir;
    NSMutableDictionary *_reads;   // rel -> @{page,total,when}
}

- (instancetype)initWithRoot:(NSString *)root stateDir:(NSString *)stateDir {
    self = [super init];
    if (self != nil) {
        _root = [[root stringByExpandingTildeInPath] copy];
        _stateDir = [stateDir copy];
        _reads = [NSMutableDictionary dictionary];
        [[NSFileManager defaultManager] createDirectoryAtPath:_stateDir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        [self loadProgress];
    }
    return self;
}

- (NSString *)root {
    return _root;
}

// ---- identifiers ---------------------------------------------------------

- (NSString *)relOfPath:(NSString *)path {
    NSString *root = [_root stringByStandardizingPath];
    NSString *full = [path stringByStandardizingPath];
    if ([full isEqualToString:root]) {
        return @"";
    }
    NSString *prefix = [root stringByAppendingString:@"/"];
    if ([full hasPrefix:prefix]) {
        return [full substringFromIndex:prefix.length];
    }
    return nil;
}

- (NSString *)pathForIdentifier:(NSString *)identifier {
    NSString *rel = PanelsDecodeIdentifier(identifier);
    if (rel == nil) {
        return nil;
    }
    NSString *root = [_root stringByStandardizingPath];
    NSString *path = rel.length == 0 ? root
        : [[root stringByAppendingPathComponent:rel] stringByStandardizingPath];
    if (![path isEqualToString:root] && ![path hasPrefix:[root stringByAppendingString:@"/"]]) {
        return nil;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return nil;
    }
    return path;
}

- (BOOL)isPDF:(NSString *)identifier {
    NSString *path = [self pathForIdentifier:identifier];
    return [[path lowercaseString] hasSuffix:@".pdf"];
}

// ---- walking -------------------------------------------------------------

- (NSArray *)sortedContents:(NSString *)path {
    NSArray *listed = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL];
    if (listed == nil) {
        return @[];
    }
    return [listed sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        return [PanelsComic compareNatural:left to:right];
    }];
}

- (void)walkRel:(NSString *)rel shelf:(NSInteger)shelf
          byDir:(NSMutableDictionary *)byDir depth:(NSInteger)depth {
    if (depth > PanelsMaxDepth) {
        return;
    }
    NSString *path = rel.length == 0 ? _root : [_root stringByAppendingPathComponent:rel];
    NSMutableArray *here = [NSMutableArray array];
    for (NSString *name in [self sortedContents:path]) {
        NSString *childRel = PanelsJoin(rel, name);
        NSString *childPath = [path stringByAppendingPathComponent:name];
        BOOL folder = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:childPath isDirectory:&folder]) {
            continue;
        }
        if (folder) {
            if (!PanelsVisibleName(name)) {
                continue;
            }
            [self walkRel:childRel shelf:shelf byDir:byDir depth:depth + 1];
            if (shelf == PanelsShelfComics && ![self hasComicsUnder:childRel byDir:byDir]) {
                if ([[PanelsComic imageFilesInFolder:childPath] count] >= 1) {
                    PanelsItem *item = [[PanelsItem alloc] init];
                    item.path = childPath;
                    item.rel = childRel;
                    item.folder = YES;
                    [here addObject:item];
                }
            }
        } else if (PanelsShelfAccepts(shelf, name)) {
            PanelsItem *item = [[PanelsItem alloc] init];
            item.path = childPath;
            item.rel = childRel;
            item.folder = NO;
            [here addObject:item];
        }
    }
    if (here.count > 0) {
        byDir[rel] = here;
    }
}

- (BOOL)hasComicsUnder:(NSString *)rel byDir:(NSDictionary *)byDir {
    for (NSString *key in byDir) {
        if ([key isEqualToString:rel] || [key hasPrefix:[rel stringByAppendingString:@"/"]]) {
            if ([byDir[key] count] > 0) {
                return YES;
            }
        }
    }
    return NO;
}

- (NSArray *)subtree:(NSString *)rel byDir:(NSDictionary *)byDir {
    NSMutableArray *out = [NSMutableArray array];
    NSArray *keys = [byDir.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        return [PanelsComic compareNatural:left to:right];
    }];
    for (NSString *key in keys) {
        if ([key isEqualToString:rel] || [key hasPrefix:[rel stringByAppendingString:@"/"]]) {
            [out addObjectsFromArray:byDir[key]];
        }
    }
    return out;
}

// ---- page counts ---------------------------------------------------------

- (NSInteger)pageCountOf:(PanelsItem *)item {
    if (!item.folder && PanelsShelfOf(item.path.lastPathComponent) == PanelsShelfBooks) {
        return 0;   // a PDF is handed to the viewer whole
    }
    return (NSInteger)[[PanelsComic pageNames:item.path] count];
}

// ---- progress ------------------------------------------------------------

- (NSString *)progressPath {
    return [_stateDir stringByAppendingPathComponent:@"progress.txt"];
}

- (void)loadProgress {
    NSString *text = [NSString stringWithContentsOfFile:[self progressPath]
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    if (text.length == 0) {
        return;
    }
    NSArray *lines = [text componentsSeparatedByString:@"\n"];
    if (lines.count == 0 || ![[lines[0] stringByTrimmingCharactersInSet:
                               [NSCharacterSet whitespaceCharacterSet]]
                              isEqualToString:PanelsProgressHeader]) {
        return;
    }
    for (NSUInteger index = 1; index < lines.count; index++) {
        NSString *line = lines[index];
        if (line.length == 0) {
            continue;
        }
        NSArray *parts = [line componentsSeparatedByString:@"|"];
        if (parts.count != 4) {
            continue;
        }
        NSString *rel = PanelsDecodeIdentifier(parts[0]);
        NSInteger page = [parts[1] integerValue];
        NSInteger total = [parts[2] integerValue];
        double when = [parts[3] doubleValue];
        if (rel.length == 0 || page < 0) {
            continue;
        }
        _reads[rel] = @{@"page": @(page), @"total": @(total), @"when": @(when)};
    }
}

- (void)saveProgress {
    NSMutableString *text = [NSMutableString stringWithFormat:@"%@\n", PanelsProgressHeader];
    for (NSString *rel in _reads) {
        NSDictionary *read = _reads[rel];
        [text appendFormat:@"%@|%@|%@|%@\n", PanelsEncodeIdentifier(rel),
                           read[@"page"], read[@"total"], read[@"when"]];
    }
    [text writeToFile:[self progressPath] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

- (NSDictionary *)readOf:(NSString *)rel {
    return rel.length > 0 ? _reads[rel] : nil;
}

- (NSArray *)recentForShelf:(NSInteger)shelf query:(NSString *)lower {
    NSMutableArray *recent = [NSMutableArray array];
    for (NSString *rel in _reads) {
        NSDictionary *read = _reads[rel];
        NSInteger page = [read[@"page"] integerValue];
        NSInteger total = [read[@"total"] integerValue];
        if (PanelsShelfOf(PanelsLeafOf(rel)) != shelf) {
            continue;
        }
        if (page <= 0 || (total > 0 && page >= total)) {
            continue;
        }
        if (![[NSFileManager defaultManager] fileExistsAtPath:
              [_root stringByAppendingPathComponent:rel]]) {
            continue;
        }
        if (lower.length > 0 && [[rel lowercaseString] rangeOfString:lower].location == NSNotFound) {
            continue;
        }
        [recent addObject:rel];
    }
    [recent sortUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        double a = [_reads[left][@"when"] doubleValue];
        double b = [_reads[right][@"when"] doubleValue];
        if (a == b) {
            return NSOrderedSame;
        }
        return a > b ? NSOrderedAscending : NSOrderedDescending;
    }];
    return recent;
}

// ---- JSON ----------------------------------------------------------------

- (NSData *)jsonData:(NSDictionary *)object {
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:&error];
    if (data == nil) {
        data = [@"{\"error\":\"could not encode the shelf\"}" dataUsingEncoding:NSUTF8StringEncoding];
    }
    return data;
}

- (NSDictionary *)comicFieldsOf:(PanelsItem *)item {
    NSDictionary *read = [self readOf:item.rel];
    BOOL pdf = !item.folder && PanelsShelfOf(item.path.lastPathComponent) == PanelsShelfBooks;
    return @{
        @"id": PanelsEncodeIdentifier(item.rel),
        @"name": item.path.lastPathComponent,
        @"title": PanelsTitle(item.path.lastPathComponent, item.folder),
        @"folder": @(item.folder),
        @"pdf": @(pdf),
        @"pages": @([self pageCountOf:item]),
        @"page": @([read[@"page"] integerValue]),
    };
}

- (NSData *)shelfJSON:(NSInteger)shelf dir:(NSString *)dir query:(NSString *)query {
    if (shelf != PanelsShelfBooks) {
        shelf = PanelsShelfComics;
    }
    NSString *clean = dir.length > 0 ? [dir stringByTrimmingCharactersInSet:
                                        [NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    while ([clean hasPrefix:@"/"]) {
        clean = [clean substringFromIndex:1];
    }
    while ([clean hasSuffix:@"/"]) {
        clean = [clean substringToIndex:clean.length - 1];
    }
    NSString *dirPath = clean.length == 0 ? _root : [_root stringByAppendingPathComponent:clean];
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:dirPath isDirectory:&isDir] || !isDir) {
        dirPath = _root;
        clean = @"";
    }

    NSMutableDictionary *byDir = [NSMutableDictionary dictionary];
    [self walkRel:clean shelf:shelf byDir:byDir depth:0];

    NSString *lower = [[query stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];

    NSMutableArray *folders = [NSMutableArray array];
    for (NSString *name in [self sortedContents:dirPath]) {
        NSString *childPath = [dirPath stringByAppendingPathComponent:name];
        BOOL folder = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:childPath isDirectory:&folder] || !folder) {
            continue;
        }
        if (!PanelsVisibleName(name)) {
            continue;
        }
        NSString *childRel = PanelsJoin(clean, name);
        NSArray *inside = [self subtree:childRel byDir:byDir];
        if (inside.count == 0) {
            continue;
        }
        PanelsItem *cover = inside[0];
        [folders addObject:@{
            @"id": PanelsEncodeIdentifier(childRel),
            @"name": name,
            @"rel": childRel,
            @"count": @(inside.count),
            @"cover": PanelsEncodeIdentifier(cover.rel),
        }];
    }

    NSMutableArray *comics = [NSMutableArray array];
    for (PanelsItem *item in byDir[clean] ?: @[]) {
        if (lower.length > 0) {
            BOOL matches = [[item.path.lastPathComponent lowercaseString] rangeOfString:lower].location != NSNotFound
                || [[item.rel lowercaseString] rangeOfString:lower].location != NSNotFound;
            if (!matches) {
                continue;
            }
        }
        [comics addObject:[self comicFieldsOf:item]];
    }

    NSMutableArray *reading = [NSMutableArray array];
    for (NSString *rel in [self recentForShelf:shelf query:lower]) {
        if ((NSInteger)reading.count >= PanelsRecentLimit) {
            break;
        }
        NSDictionary *read = _reads[rel];
        [reading addObject:@{
            @"id": PanelsEncodeIdentifier(rel),
            @"title": PanelsTitle(PanelsLeafOf(rel), NO),
            @"page": read[@"page"],
            @"total": read[@"total"],
        }];
    }

    NSString *parent = PanelsParentOf(clean);
    NSMutableString *crumb = [NSMutableString stringWithString:_root.lastPathComponent];
    for (NSString *part in [clean componentsSeparatedByString:@"/"]) {
        if (part.length > 0) {
            [crumb appendFormat:@" \u203a %@", part];
        }
    }

    NSDictionary *shelf01 = @{
        @"root": _root.lastPathComponent ?: @"Library",
        @"shelf": @(shelf),
        @"shelfLabel": shelf == PanelsShelfBooks ? @"Books" : @"Comics",
        @"dir": clean,
        @"crumb": crumb,
        @"up": clean.length == 0 ? [NSNull null] : PanelsEncodeIdentifier(parent),
        @"upRel": clean.length == 0 ? [NSNull null] : parent,
        @"folders": folders,
        @"comics": comics,
        @"reading": reading,
    };
    return [self jsonData:shelf01];
}

- (NSData *)comicJSON:(NSString *)identifier {
    NSString *path = [self pathForIdentifier:identifier];
    if (path == nil) {
        return nil;
    }
    NSString *rel = [self relOfPath:path];
    PanelsItem *item = [[PanelsItem alloc] init];
    item.path = path;
    item.rel = rel;
    item.folder = NO;
    BOOL folder = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
    item.folder = folder;

    NSDictionary *read = [self readOf:rel];
    NSDictionary *next = [self neighbourOf:path step:1];
    NSDictionary *previous = [self neighbourOf:path step:-1];
    NSDictionary *fields = @{
        @"id": identifier,
        @"name": path.lastPathComponent,
        @"title": PanelsTitle(path.lastPathComponent, folder),
        @"folder": @(folder),
        @"pdf": @(!folder && PanelsShelfOf(path.lastPathComponent) == PanelsShelfBooks),
        @"pages": @([self pageCountOf:item]),
        @"page": @([read[@"page"] integerValue]),
        @"total": @([read[@"total"] integerValue]),
        @"next": next ?: [NSNull null],
        @"prev": previous ?: [NSNull null],
        @"guides": @NO,
    };
    return [self jsonData:fields];
}

- (NSDictionary *)neighbourOf:(NSString *)path step:(NSInteger)step {
    NSString *parent = [path stringByDeletingLastPathComponent];
    NSArray *siblings = [self sortedContents:parent];
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *name in siblings) {
        BOOL folder = NO;
        NSString *full = [parent stringByAppendingPathComponent:name];
        if (![[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&folder] || folder) {
            continue;
        }
        if (PanelsShelfAccepts(PanelsShelfComics, name)) {
            [names addObject:name];
        }
    }
    NSUInteger index = [names indexOfObject:path.lastPathComponent];
    if (index == NSNotFound) {
        return nil;
    }
    NSInteger target = (NSInteger)index + step;
    if (target < 0 || target >= (NSInteger)names.count) {
        return nil;
    }
    NSString *name = names[(NSUInteger)target];
    NSString *rel = [self relOfPath:[parent stringByAppendingPathComponent:name]];
    if (rel == nil) {
        return nil;
    }
    return @{@"id": PanelsEncodeIdentifier(rel), @"name": name};
}

- (NSData *)progressJSON:(NSString *)identifier {
    NSString *rel = PanelsDecodeIdentifier(identifier);
    NSDictionary *read = [self readOf:rel ?: @""];
    NSDictionary *fields = @{
        @"page": @([read[@"page"] integerValue]),
        @"total": @([read[@"total"] integerValue]),
    };
    return [self jsonData:fields];
}

- (NSData *)saveProgress:(NSString *)identifier page:(NSInteger)page total:(NSInteger)total {
    NSString *rel = PanelsDecodeIdentifier(identifier);
    if (rel.length == 0) {
        return nil;
    }
    if (page <= 0) {
        [_reads removeObjectForKey:rel];
    } else {
        double when = [[NSDate date] timeIntervalSince1970] * 1000.0;
        _reads[rel] = @{@"page": @(page), @"total": @(total), @"when": @(when)};
    }
    [self saveProgress];
    NSDictionary *fields = @{@"ok": @YES, @"page": @(page), @"total": @(total)};
    return [self jsonData:fields];
}

// ---- pages ---------------------------------------------------------------

- (NSData *)pageData:(NSString *)identifier index:(NSInteger)index type:(NSString **)type {
    if (type != NULL) {
        *type = nil;
    }
    NSString *path = [self pathForIdentifier:identifier];
    if (path == nil) {
        return nil;
    }
    NSArray *names = [PanelsComic pageNames:path];
    if (index < 1 || index > (NSInteger)names.count) {
        return nil;
    }
    NSString *name = names[(NSUInteger)(index - 1)];
    NSData *data = [PanelsComic dataForPage:name inComic:path];
    if (data.length == 0) {
        return nil;
    }
    if (type != NULL) {
        *type = [PanelsComic contentTypeForName:name];
    }
    return data;
}

- (NSData *)coverData:(NSString *)identifier width:(CGFloat)width {
    NSString *path = [self pathForIdentifier:identifier];
    if (path == nil || [self isPDF:identifier]) {
        return nil;
    }
    NSArray *names = [PanelsComic pageNames:path];
    if (names.count == 0) {
        return nil;
    }
    NSData *first = [PanelsComic dataForPage:names[0] inComic:path];
    return PanelsThumbnail(first, width);
}

@end
