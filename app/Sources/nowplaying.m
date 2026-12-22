// Prints a line of JSON whenever what is playing on this Mac changes, with the cover art. Keyboard HUD runs it inside
// /usr/bin/perl (see nowplaying.pl), because macOS answers this question only for its own programs.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <signal.h>

static id get(id o, NSString *k) { SEL s = NSSelectorFromString(k); return o && [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
static BOOL yes(id o, NSString *k) { SEL s = NSSelectorFromString(k); return [o respondsToSelector:s] && ((BOOL (*)(id, SEL))objc_msgSend)(o, s); }
static dispatch_queue_t queue; static NSString *lastLine, *artKey, *artText; static int artTries, artTurn; static BOOL artBusy;

/// 160 x 160 is enough for the keyboard's screen, whatever the original size.
static NSString *small(NSData *d) {
    CGImageSourceRef s = d ? CGImageSourceCreateWithData((__bridge CFDataRef)d, NULL) : NULL; if (!s) return nil;
    NSDictionary *o = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @160, (id)kCGImageSourceCreateThumbnailWithTransform: @YES};
    CGImageRef i = CGImageSourceCreateThumbnailAtIndex(s, 0, (__bridge CFDictionaryRef)o); CFRelease(s); if (!i) return nil;
    NSData *png = [[[NSBitmapImageRep alloc] initWithCGImage:i] representationUsingType:NSBitmapImageFileTypePNG properties:@{}]; CGImageRelease(i); return [png base64EncodedStringWithOptions:0];
}
static void fetch(Class R, id path, NSString *key) {
    SEL s = NSSelectorFromString(@"requestNowPlayingItemArtworkOnQueue:completion:"); id r = ((id (*)(id, SEL, id))objc_msgSend)([R alloc], NSSelectorFromString(@"initWithPlayerPath:"), path);
    if (![r respondsToSelector:s]) return;
    artBusy = YES; int turn = ++artTurn;
    ((void (*)(id, SEL, dispatch_queue_t, id))objc_msgSend)(r, s, queue, ^(id a, NSError *e) { if (turn != artTurn) return; artBusy = NO; if ([key isEqual:artKey]) artText = small(get(a, @"imageData")); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), queue, ^{ if (turn == artTurn) artBusy = NO; });
}
static void look(void) {
    Class R = NSClassFromString(@"MRNowPlayingRequest"); id item = get(R, @"localNowPlayingItem"), path = get(R, @"localNowPlayingPlayerPath"), client = get(path, @"client");
    NSDictionary *i = get(item, @"nowPlayingInfo"); NSMutableDictionary *o = [NSMutableDictionary dictionary];
    id (^v)(NSString *) = ^id(NSString *k) { return i[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k]]; };
    if ([v(@"Title") isKindOfClass:NSString.class]) {
        for (NSString *k in @[@"Title", @"Artist", @"Album", @"Duration", @"ElapsedTime", @"PlaybackRate"]) { id x = v(k); if ([x isKindOfClass:NSString.class] || ([x isKindOfClass:NSNumber.class] && isfinite([x doubleValue]))) o[k] = x; }
        if ([v(@"Timestamp") isKindOfClass:NSDate.class]) o[@"At"] = @([v(@"Timestamp") timeIntervalSince1970]);
        o[@"Playing"] = @(yes(R, @"localIsPlaying")); id parent = get(client, @"parentApplicationBundleIdentifier"), app = get(client, @"bundleIdentifier"); o[@"App"] = parent ?: app ?: @"";   // Safari plays through a helper
        NSString *key = [NSString stringWithFormat:@"%@\n%@\n%@\n%@\n%@", o[@"App"], o[@"Title"], o[@"Artist"], o[@"Album"], v(@"ArtworkIdentifier")];
        if (![key isEqual:artKey]) { artKey = key; artText = nil; artTries = 0; artBusy = NO; artTurn++; }
        if (!artText && !artBusy && path && artTries < 10) { artTries++; fetch(R, path, key); }              // often ready only a moment after the song
        if (artText) o[@"Art"] = artText;
    }
    NSData *d = [NSJSONSerialization dataWithJSONObject:o options:NSJSONWritingSortedKeys error:nil]; NSString *l = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"{}";
    if (![l isEqual:lastLine]) { lastLine = l; [NSFileHandle.fileHandleWithStandardOutput writeData:[[l stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]]; }
}
__attribute__((visibility("default"))) void hud_nowplaying(void) {
    [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/MediaRemote.framework"] load]; signal(SIGPIPE, SIG_DFL);
    pid_t parent = getppid(); queue = dispatch_queue_create("look", NULL); dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(t, DISPATCH_TIME_NOW, NSEC_PER_SEC / 2, NSEC_PER_SEC / 10); dispatch_source_set_event_handler(t, ^{ if (getppid() != parent) exit(0); @autoreleasepool { look(); } }); dispatch_resume(t);
    CFRunLoopRun(); for (;;) pause();
}
