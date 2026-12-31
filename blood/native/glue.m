// The menu bar item: what Blood's own UI package does not offer yet (anomalyco/blood issue 169).
#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#include <fcntl.h>
#include <unistd.h>

static NSStatusItem *item;
static int ends[2]; // tells Blood's loop about clicks ('c'), new numbers ('n') clicks elsewhere ('x') and waking up ('w')
static BOOL clicked, woke;
static NSTimeInterval dismissed;
static id outside, switched;

// Blood's window code puts the app in the Dock whenever a window opens.
@interface DWApp : NSApplication
@end
@implementation DWApp
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy {
    return policy == NSApplicationActivationPolicyRegular ? YES : [super setActivationPolicy:policy];
}
@end

static NSAttributedString *title(NSArray<NSArray<NSString *> *> *bars) {
    NSMutableAttributedString *out = [NSMutableAttributedString new];
    NSDictionary *style = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium]};
    NSImageSymbolConfiguration *size = [NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightMedium];
    for (NSArray<NSString *> *bar in bars) {
        if (out.length) [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"   " attributes:style]];
        NSImage *image = [[NSImage imageWithSystemSymbolName:bar[1] accessibilityDescription:nil] imageWithSymbolConfiguration:size];
        if (image) {
            image.template = YES;
            NSTextAttachment *icon = [NSTextAttachment new];
            icon.image = image;
            icon.bounds = NSMakeRect(0, -2, image.size.width, image.size.height);
            [out appendAttributedString:[NSAttributedString attributedStringWithAttachment:icon]];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:style]];
        }
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:bar[2] attributes:style]];
    }
    return out;
}

static void render(NSString *text) {
    NSMutableArray *bars = [NSMutableArray new], *spoken = [NSMutableArray new];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *part = [line componentsSeparatedByString:@"\t"];
        if (![part[0] isEqual:@"bar"] || part.count != 4) continue;
        [bars addObject:part];
        [spoken addObject:part[3]];
    }
    // With nothing to show, a symbol keeps the way into the panel.
    if (!bars.count) [bars addObject:@[@"bar", @"gauge.with.needle", @"", @"Dogwatch"]];
    item.button.attributedTitle = title(bars);
    item.button.toolTip = spoken.count ? [spoken componentsJoinedByString:@", "] : @"Dogwatch";
    item.button.accessibilityLabel = item.button.toolTip;
}

void dw_show(const uint8_t *bytes, size_t length) {
    @autoreleasepool {
        NSString *text = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
        if (text) dispatch_async(dispatch_get_main_queue(), ^{ render(text); });
        write(ends[1], "n", 1); // full while nobody reads, which is fine: one is enough
    }
}

// Makes dw_wait look again, whatever way the news came in.
static void nudge(void) {
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

@interface DWItem : NSObject
@end
@implementation DWItem
- (void)quit:(id)sender { exit(0); }
- (void)press:(id)sender {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseDown || event.modifierFlags & NSEventModifierFlagControl) {
        NSMenu *menu = [NSMenu new];
        [menu addItemWithTitle:@"Quit Dogwatch" action:@selector(quit:) keyEquivalent:@"q"].target = self;
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, item.button.bounds.size.height + 4) inView:item.button];
        return;
    }
    // The click that dismissed the panel may have been on this very item.
    if (NSProcessInfo.processInfo.systemUptime - dismissed < 0.3) return;
    clicked = YES;
    write(ends[1], "c", 1);
    nudge();
}
@end

int32_t dw_open(uint64_t click) {
    static DWItem *target;
    @autoreleasepool {
        if (pipe(ends)) return -1;
        fcntl(ends[0], F_SETFL, O_NONBLOCK);
        fcntl(ends[1], F_SETFL, O_NONBLOCK);
        fcntl(ends[0], F_SETFD, FD_CLOEXEC);
        fcntl(ends[1], F_SETFD, FD_CLOEXEC);
        [DWApp sharedApplication];
        NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
        [NSApp finishLaunching];
        target = [DWItem new];
        item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        item.button.title = @"…";
        item.button.target = target;
        item.button.action = @selector(press:);
        [item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
        // The workers' clocks stand still while the Mac sleeps. A few seconds let the network come back.
        [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidWakeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ woke = YES; write(ends[1], "w", 1); nudge(); });
        }];
        if (click) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [item.button performClick:nil]; });
        return ends[0];
    }
}

uint64_t dw_wait(void) {
    while (!clicked && !woke) @autoreleasepool {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
    }
    uint64_t why = clicked ? 1 : 0;
    clicked = woke = NO;
    return why;
}

uint64_t dw_news(void) {
    char bytes[256];
    uint64_t seen = 0;
    for (ssize_t n; (n = read(ends[0], bytes, sizeof bytes)) > 0;)
        for (ssize_t i = 0; i < n; i++) seen |= bytes[i] == 'c' ? 1 : bytes[i] == 'n' ? 2 : bytes[i] == 'x' ? 4 : 8;
    if (seen & 1) clicked = NO;
    if (seen & 8) woke = NO;
    return seen;
}

// While the panel is open, a click in another app or a switch to one dismisses it.
void dw_panel(uint64_t open) {
    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    if (open) {
        void (^leave)(void) = ^{ dismissed = NSProcessInfo.processInfo.systemUptime; write(ends[1], "x", 1); };
        outside = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *event) { leave(); }];
        // Opening the panel makes macOS announce the app in front once more, which is no switch.
        pid_t front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        switched = [center addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
            if (app.processIdentifier != getpid() && app.processIdentifier != front) leave();
        }];
    } else {
        if (outside) [NSEvent removeMonitor:outside];
        if (switched) [center removeObserver:switched];
        outside = switched = nil;
    }
}

uint64_t dw_login(uint64_t change) {
    @autoreleasepool {
        SMAppService *app = SMAppService.mainAppService;
        NSError *error = nil;
        if (change == 1) [app registerAndReturnError:&error];
        if (change == 2) [app unregisterAndReturnError:&error];
        return app.status;
    }
}

// The panel hangs under the menu bar item, kept on its screen. An item without a screen, because the
// menu bar is full or macOS hides it, gets the panel at the top right of the main one.
static NSRect screen(void) { return (item.button.window.screen ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject).visibleFrame; }
float dw_left(float width) {
    CGFloat right = NSMaxX(screen()) - width - 8;
    if (!item.button.window.screen) return right;
    return fmax(NSMinX(screen()) + 8, fmin(NSMidX(item.button.window.frame) - width / 2, right));
}
float dw_top(void) { return (item.button.window.screen ? NSMinY(item.button.window.frame) : NSMaxY(screen())) - 6; }
float dw_room(void) { return fmax(200, screen().size.height - 24); }

// Refuses redirects, so a token only ever reaches the host it was meant for.
@interface DWNoRedirects : NSObject <NSURLSessionTaskDelegate>
@end
@implementation DWNoRedirects
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))done { done(nil); }
@end

uint64_t dw_get(const uint8_t *url, size_t urlLength, const uint8_t *headers, size_t headersLength, uint8_t *out, size_t room) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Ephemeral: no disk cache, cookies or stored credentials.
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPShouldSetCookies = NO;
        config.URLCache = nil;
        config.URLCredentialStorage = nil;
        config.timeoutIntervalForRequest = 10;
        config.timeoutIntervalForResource = 20;
        session = [NSURLSession sessionWithConfiguration:config delegate:[DWNoRedirects new] delegateQueue:nil];
    });
    @autoreleasepool {
        NSURL *target = [NSURL URLWithString:[[NSString alloc] initWithBytes:url length:urlLength encoding:NSUTF8StringEncoding]];
        if (![target.scheme isEqual:@"https"]) return 0;
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:target];
        NSString *lines = [[NSString alloc] initWithBytes:headers length:headersLength encoding:NSUTF8StringEncoding];
        for (NSString *line in [lines componentsSeparatedByString:@"\n"]) {
            NSRange colon = [line rangeOfString:@": "];
            if (colon.length) [request setValue:[line substringFromIndex:NSMaxRange(colon)] forHTTPHeaderField:[line substringToIndex:colon.location]];
        }
        __block uint64_t result = 0;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (!error && data.length <= room) {
                memcpy(out, data.bytes, data.length);
                result = ((uint64_t)((NSHTTPURLResponse *)response).statusCode << 32) | data.length;
            }
            dispatch_semaphore_signal(done);
        }] resume];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER); // the session's own timeouts end it
        return result;
    }
}
