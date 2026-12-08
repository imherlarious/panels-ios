#import "PanelsComic.h"

#import <string.h>
#import <zlib.h>

// A ZIP's central directory, read straight out of the file. Only the directory
// is held in memory: a page is pulled out by offset when it is actually shown,
// which is what keeps a 300 MB comic inside the iPad 2's RAM.

static uint16_t PanelsU16(const uint8_t *bytes) {
    return (uint16_t)(bytes[0] | (bytes[1] << 8));
}

static uint32_t PanelsU32(const uint8_t *bytes) {
    return (uint32_t)(bytes[0] | (bytes[1] << 8) | (bytes[2] << 16)
                      | ((uint32_t)bytes[3] << 24));
}

static NSData *PanelsReadAt(NSFileHandle *handle, unsigned long long offset, NSUInteger length) {
    if (length == 0) {
        return [NSData data];
    }
    @try {
        [handle seekToFileOffset:offset];
        return [handle readDataOfLength:length];
    } @catch (NSException *exception) {
        return nil;
    }
}

static BOOL PanelsIsPageName(NSString *name) {
    NSString *lower = [name lowercaseString];
    if ([lower hasPrefix:@"__macosx/"] || [lower rangeOfString:@"/__macosx/"].location != NSNotFound) {
        return NO;
    }
    NSString *base = [lower lastPathComponent];
    if (base.length == 0 || [base hasPrefix:@"."]) {
        return NO;
    }
    NSArray *suffixes = @[@".jpg", @".jpeg", @".png", @".webp", @".bmp"];
    for (NSString *suffix in suffixes) {
        if ([base hasSuffix:suffix]) {
            return YES;
        }
    }
    return NO;
}

@implementation PanelsComic

+ (NSInteger)compareNatural:(NSString *)a to:(NSString *)b {
    if (a == nil) {
        a = @"";
    }
    if (b == nil) {
        b = @"";
    }
    NSUInteger i = 0;
    NSUInteger j = 0;
    while (i < a.length && j < b.length) {
        unichar ca = [a characterAtIndex:i];
        unichar cb = [b characterAtIndex:j];
        if (ca >= '0' && ca <= '9' && cb >= '0' && cb <= '9') {
            NSUInteger startA = i;
            while (i < a.length && [a characterAtIndex:i] >= '0' && [a characterAtIndex:i] <= '9') {
                i++;
            }
            NSUInteger startB = j;
            while (j < b.length && [b characterAtIndex:j] >= '0' && [b characterAtIndex:j] <= '9') {
                j++;
            }
            long long valueA = [[a substringWithRange:NSMakeRange(startA, i - startA)] longLongValue];
            long long valueB = [[b substringWithRange:NSMakeRange(startB, j - startB)] longLongValue];
            if (valueA != valueB) {
                return valueA < valueB ? NSOrderedAscending : NSOrderedDescending;
            }
            continue;
        }
        unichar lowerA = (ca >= 'A' && ca <= 'Z') ? (unichar)(ca + 32) : ca;
        unichar lowerB = (cb >= 'A' && cb <= 'Z') ? (unichar)(cb + 32) : cb;
        if (lowerA != lowerB) {
            return lowerA < lowerB ? NSOrderedAscending : NSOrderedDescending;
        }
        i++;
        j++;
    }
    if (i < a.length) {
        return NSOrderedDescending;
    }
    if (j < b.length) {
        return NSOrderedAscending;
    }
    return NSOrderedSame;
}

+ (NSArray *)imageFilesInFolder:(NSString *)path {
    NSFileManager *files = [NSFileManager defaultManager];
    NSArray *listed = [files contentsOfDirectoryAtPath:path error:NULL];
    NSMutableArray *pages = [NSMutableArray array];
    for (NSString *name in listed) {
        NSString *full = [path stringByAppendingPathComponent:name];
        BOOL folder = NO;
        if ([files fileExistsAtPath:full isDirectory:&folder] && !folder && PanelsIsPageName(name)) {
            [pages addObject:name];
        }
    }
    return [pages sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        return [PanelsComic compareNatural:left to:right];
    }];
}

+ (NSData *)centralDirectory:(NSString *)path {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (handle == nil) {
        return nil;
    }
    unsigned long long size = [handle seekToEndOfFile];
    if (size < 22) {
        return nil;
    }
    NSUInteger tail = (NSUInteger)MIN((unsigned long long)66000, size);
    NSData *ending = PanelsReadAt(handle, size - tail, tail);
    if (ending.length < 22) {
        return nil;
    }
    const uint8_t *bytes = ending.bytes;
    NSInteger found = -1;
    for (NSInteger index = (NSInteger)ending.length - 22; index >= 0; index--) {
        if (bytes[index] == 0x50 && bytes[index + 1] == 0x4b
            && bytes[index + 2] == 0x05 && bytes[index + 3] == 0x06) {
            found = index;
            break;
        }
    }
    if (found < 0) {
        return nil;
    }
    uint32_t directorySize = PanelsU32(bytes + found + 12);
    uint32_t directoryOffset = PanelsU32(bytes + found + 16);
    if (directorySize == 0 || directorySize > 64u * 1024u * 1024u) {
        return nil;
    }
    return PanelsReadAt(handle, directoryOffset, directorySize);
}

/// Walks the central directory, calling back for every file entry.
typedef void (^PanelsEntryBlock)(NSString *name, uint16_t method, uint32_t compressed,
                                 uint32_t uncompressed, uint32_t localOffset);

+ (void)enumerateEntries:(NSString *)path block:(PanelsEntryBlock)block {
    NSData *directory = [self centralDirectory:path];
    if (directory.length == 0) {
        return;
    }
    const uint8_t *bytes = directory.bytes;
    NSUInteger index = 0;
    while (index + 46 <= directory.length) {
        if (!(bytes[index] == 0x50 && bytes[index + 1] == 0x4b
              && bytes[index + 2] == 0x01 && bytes[index + 3] == 0x02)) {
            break;
        }
        uint16_t method = PanelsU16(bytes + index + 10);
        uint32_t compressed = PanelsU32(bytes + index + 20);
        uint32_t uncompressed = PanelsU32(bytes + index + 24);
        uint16_t nameLength = PanelsU16(bytes + index + 28);
        uint16_t extraLength = PanelsU16(bytes + index + 30);
        uint16_t commentLength = PanelsU16(bytes + index + 32);
        uint32_t localOffset = PanelsU32(bytes + index + 42);
        if (index + 46 + nameLength > directory.length) {
            break;
        }
        NSData *nameData = [directory subdataWithRange:NSMakeRange(index + 46, nameLength)];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding];
        if (name == nil) {
            name = [[NSString alloc] initWithData:nameData encoding:NSISOLatin1StringEncoding];
        }
        if (name.length > 0 && ![name hasSuffix:@"/"]) {
            block(name, method, compressed, uncompressed, localOffset);
        }
        index += 46 + nameLength + extraLength + commentLength;
    }
}

+ (NSArray *)pageNames:(NSString *)path {
    BOOL folder = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder) {
        return [self imageFilesInFolder:path];
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return @[];
    }
    if ([[path lowercaseString] hasSuffix:@".pdf"]) {
        return @[];
    }
    NSMutableArray *names = [NSMutableArray array];
    [self enumerateEntries:path block:^(NSString *name, uint16_t method, uint32_t compressed,
                                        uint32_t uncompressed, uint32_t localOffset) {
        if (PanelsIsPageName(name)) {
            [names addObject:name];
        }
    }];
    return [names sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        return [PanelsComic compareNatural:left to:right];
    }];
}

static NSData *PanelsInflate(NSData *deflated, NSUInteger expected) {
    if (deflated.length == 0) {
        return [NSData data];
    }
    if (expected == 0) {
        return nil;
    }
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -15) != Z_OK) {
        return nil;
    }
    NSMutableData *output = [NSMutableData dataWithLength:expected];
    stream.next_in = (Bytef *)deflated.bytes;
    stream.avail_in = (uInt)deflated.length;
    stream.next_out = (Bytef *)output.mutableBytes;
    stream.avail_out = (uInt)output.length;
    int status = inflate(&stream, Z_FINISH);
    NSUInteger produced = output.length - stream.avail_out;
    inflateEnd(&stream);
    if (status != Z_STREAM_END) {
        return nil;
    }
    return [output subdataWithRange:NSMakeRange(0, produced)];
}

+ (NSData *)dataForPage:(NSString *)name inComic:(NSString *)path {
    BOOL folder = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder) {
        return [NSData dataWithContentsOfFile:[path stringByAppendingPathComponent:name]];
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (handle == nil) {
        return nil;
    }
    __block uint16_t foundMethod = 0;
    __block uint32_t foundCompressed = 0;
    __block uint32_t foundUncompressed = 0;
    __block uint32_t foundOffset = 0;
    __block BOOL found = NO;
    [self enumerateEntries:path block:^(NSString *entry, uint16_t method, uint32_t compressed,
                                        uint32_t uncompressed, uint32_t localOffset) {
        if (!found && [entry isEqualToString:name]) {
            found = YES;
            foundMethod = method;
            foundCompressed = compressed;
            foundUncompressed = uncompressed;
            foundOffset = localOffset;
        }
    }];
    if (!found) {
        return nil;
    }
    NSData *header = PanelsReadAt(handle, foundOffset, 30);
    if (header.length < 30) {
        return nil;
    }
    const uint8_t *bytes = header.bytes;
    if (!(bytes[0] == 0x50 && bytes[1] == 0x4b && bytes[2] == 0x03 && bytes[3] == 0x04)) {
        return nil;
    }
    uint16_t nameLength = PanelsU16(bytes + 26);
    uint16_t extraLength = PanelsU16(bytes + 28);
    unsigned long long dataOffset = (unsigned long long)foundOffset + 30 + nameLength + extraLength;
    NSData *raw = PanelsReadAt(handle, dataOffset, foundCompressed);
    if (raw.length == 0 && foundCompressed > 0) {
        return nil;
    }
    if (foundMethod == 0) {
        return raw;
    }
    if (foundMethod == 8) {
        return PanelsInflate(raw, foundUncompressed);
    }
    return nil;
}

+ (NSString *)contentTypeForName:(NSString *)name {
    NSString *lower = [name lowercaseString];
    if ([lower hasSuffix:@".png"]) {
        return @"image/png";
    }
    if ([lower hasSuffix:@".jpg"] || [lower hasSuffix:@".jpeg"]) {
        return @"image/jpeg";
    }
    if ([lower hasSuffix:@".bmp"]) {
        return @"image/bmp";
    }
    if ([lower hasSuffix:@".webp"]) {
        return @"image/webp";
    }
    return @"application/octet-stream";
}

@end
