// duo-pose: moves a foldable iOS Simulator's hinge and turns it, and touches any simulator's
// screen, from inside the simulator.
//
// Orbito runs it with `xcrun simctl spawn <udid> duo-pose serve` while it records an iPhone Duo,
// and writes it a line for each pose its buttons ask for. No command of Xcode's moves the hinge;
// the simulator takes it from the same event its own window's hinge slider sends: a
// vendor-defined HID event carrying a small dictionary, which this posts through a virtual HID
// service. Built for the iOS Simulator by scripts/build-duo-pose.sh.
//
//   duo-pose hinge <0-180>          the hinge angle: 0 closed, 180 open flat
//   duo-pose orient <orientation>   portrait, pud, landscape-left, landscape-right, faceup, facedown
//   duo-pose tap <screen> <x> <y>   a tap on a screen: its unique ID (Xcode's `devicectl device
//                                   info displays`), and where, 0-1 of the panel from its top left
//   duo-pose swipe <screen> <x1> <y1> <x2> <y2> <seconds> [flick]
//                                   a finger drawn from one point to another, easing to a stop,
//                                   or with flick lifted at speed
//   duo-pose hold <screen> <x> <y> <seconds>    a finger held still
//   duo-pose warm <screen>          makes a screen ready to be touched, so its first touch isn't late
//   duo-pose type <base64> [seconds]  types text (UTF-8, base64) on a keyboard, a key at a time,
//                                   `seconds` apart (0.06); what a US keyboard has, and return,
//                                   tab and backspace (\n, \t, \b)
//   duo-pose key <name>             one key: return, tab, delete, escape, space, up, down, left, right
//   duo-pose tree                   what the app in front shows, as VoiceOver reads it: one line,
//                                   "tree " and JSON {app, width, height, elements: [{label, value,
//                                   id, traits, frame: [x, y, w, h] 0-1 of the screen}]}, only
//                                   elements at least partly on screen, and below: how many more
//                                   there are below it (scrolled to)
//   duo-pose serve                  any of these, a line each on standard input, until it closes
//
// A touch goes the way the hinge does: an event (a digitizer's here) posted through a virtual
// HID service, one for each screen touched, which names the screen as the simulator's own
// touchscreen services do.

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/message.h>

// The simulator's own controls' service: its usage page and usage.
static const uint32_t kPage = 0xFF61, kUsage = 91;

/// What the HID event system asks of a virtual service: its properties, and nothing more.
@interface PoseService : NSObject
@property NSDictionary *properties;
@property dispatch_semaphore_t opened;
@end

@implementation PoseService
- (BOOL)setProperty:(id)value forKey:(NSString *)key forService:(id)service {
    if ([key isEqualToString:@"DeviceOpenedByEventSystem"]) dispatch_semaphore_signal(self.opened);
    return YES;
}
- (id)propertyForKey:(NSString *)key forService:(id)service { return self.properties[key]; }
- (id)copyEventMatching:(NSDictionary *)matching forService:(id)service { return nil; }
- (BOOL)setOutputEvent:(id)event forService:(id)service { return NO; }
- (void)notification:(NSInteger)type withProperty:(NSDictionary *)property forService:(id)service {}
@end

static id service;
static Class Service;
/// (Kept: the event system holds a service's delegate weakly.)
static NSMutableArray *delegates;

/// A virtual HID service with these properties, once the event system has opened it; nil if it
/// doesn't within 3 s.
static id openService(NSDictionary *properties, const char *queue) {
    PoseService *delegate = [PoseService new];
    delegate.properties = properties;
    delegate.opened = dispatch_semaphore_create(0);
    if (!delegates) delegates = [NSMutableArray new];
    [delegates addObject:delegate];
    id made = [Service new];
    ((void (*)(id, SEL, id))objc_msgSend)(made, NSSelectorFromString(@"setDispatchQueue:"), dispatch_queue_create(queue, NULL));
    ((void (*)(id, SEL, id))objc_msgSend)(made, NSSelectorFromString(@"setDelegate:"), delegate);
    ((void (*)(id, SEL))objc_msgSend)(made, NSSelectorFromString(@"activate"));
    return dispatch_semaphore_wait(delegate.opened, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) ? nil : made;
}

static CFTypeRef (*createEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, const uint8_t *, CFIndex, uint32_t);
static CFDataRef (*serialize)(CFTypeRef, CFOptionFlags);

/// Posts one of the simulator's controls' values.
static BOOL post(NSString *control, NSString *type, id value) {
    NSDictionary *what = @{ @"value": value, @"provider": @"com.apple.Virtualization.VirtualMachines", @"source": control, @"type": type };
    NSData *data = CFBridgingRelease(serialize((__bridge CFTypeRef)what, 1 /* binary */));
    if (!data) return NO;
    id event = CFBridgingRelease(createEvent(kCFAllocatorDefault, mach_absolute_time(), kPage, kUsage, 0, data.bytes, data.length, 0));
    return event && ((BOOL (*)(id, SEL, id))objc_msgSend)(service, NSSelectorFromString(@"dispatchEvent:"), event);
}

// MARK: Touches

static CFTypeRef (*createHand)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
static CFTypeRef (*createFinger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
static void (*appendEvent)(CFTypeRef, CFTypeRef, uint32_t);
static void (*setInteger)(CFTypeRef, uint32_t, long);
static NSMutableDictionary<NSString *, id> *touchscreens;

/// The touchscreen service of the screen with this unique ID, made the first time it's touched.
static id touchscreen(NSString *screen) {
    if (!createHand || !createFinger || !appendEvent || !setInteger) return nil;
    if (!touchscreens) touchscreens = [NSMutableDictionary new];
    if (!touchscreens[screen]) {
        touchscreens[screen] = openService(@{ @"PrimaryUsagePage": @0x0D, @"PrimaryUsage": @0x04,
                                       @"DeviceUsagePairs": @[@{ @"DeviceUsagePage": @0x0D, @"DeviceUsage": @0x04 }],
                                       @"Transport": @"Virtual", @"Product": @"Orbito touch", @"Built-In": @YES,
                                       @"DisplayIntegrated": @YES, @"displayUUID": screen }, "app.orbito.duo-pose.touch");
        // (The event system takes a moment to route a new service's events.)
        usleep(250000);
    }
    return touchscreens[screen];
}

enum { fingerDown, fingerMoved, fingerUp };

/// One moment of a finger on a screen: down, moved or lifted at x, y (0-1 of the panel).
static BOOL finger(id screen, double x, double y, int phase) {
    uint32_t mask = phase == fingerMoved ? 4 /* position */ : 3 /* range, touch */;
    Boolean on = phase != fingerUp;
    uint64_t now = mach_absolute_time();
    CFTypeRef hand = createHand(kCFAllocatorDefault, now, 3 /* a hand */, 0, 0, mask, 0, x, y, 0, 0, 0, on, on, 0);
    setInteger(hand, 0xB0019 /* digitizer: display integrated */, 1);
    CFTypeRef one = createFinger(kCFAllocatorDefault, now, 1, 2, mask, x, y, 0, on ? 1 : 0, 0, on, on, 0);
    appendEvent(hand, one, 0);
    CFRelease(one);
    BOOL sent = ((BOOL (*)(id, SEL, id))objc_msgSend)(screen, NSSelectorFromString(@"dispatchEvent:"), (__bridge id)hand);
    CFRelease(hand);
    return sent;
}

/// A finger put down at one point, drawn to another over `seconds` and lifted (the same point:
/// held there). It eases away and to a stop, so a list stays where it's let go; a flick keeps
/// its speed to the end, and the list runs on.
static BOOL draw(id screen, double x1, double y1, double x2, double y2, double seconds, BOOL flick) {
    if (!finger(screen, x1, y1, fingerDown)) return NO;
    int steps = MAX(1, (int)(seconds * 60));
    for (int i = 1; i <= steps; i++) {
        usleep((useconds_t)(seconds / steps * 1e6));
        double t = (double)i / steps;
        double eased = flick ? t * t : t * t * (3 - 2 * t);
        if (x1 != x2 || y1 != y2) finger(screen, x1 + (x2 - x1) * eased, y1 + (y2 - y1) * eased, fingerMoved);
    }
    return finger(screen, x2, y2, fingerUp);
}

// MARK: Keys

static CFTypeRef (*createKey)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t);
static id keyboard;

/// One key of the keyboard, down or up, by its usage on the keyboard page.
static BOOL key(uint32_t usage, BOOL down) {
    if (!createKey) return NO;
    if (!keyboard) {
        keyboard = openService(@{ @"PrimaryUsagePage": @0x01, @"PrimaryUsage": @0x06,
                                  @"DeviceUsagePairs": @[@{ @"DeviceUsagePage": @0x01, @"DeviceUsage": @0x06 }],
                                  @"Transport": @"Virtual", @"Product": @"Orbito keys", @"Built-In": @YES }, "app.orbito.duo-pose.keys");
        usleep(250000);
    }
    if (!keyboard) return NO;
    CFTypeRef event = createKey(kCFAllocatorDefault, mach_absolute_time(), 0x07, usage, down, 0);
    BOOL sent = event && ((BOOL (*)(id, SEL, id))objc_msgSend)(keyboard, NSSelectorFromString(@"dispatchEvent:"), (__bridge id)event);
    if (event) CFRelease(event);
    return sent;
}

/// A key pressed and let go, with shift held if it needs it.
static BOOL press(uint32_t usage, BOOL shift) {
    if (shift) { key(0xE1, YES); usleep(8000); }
    BOOL sent = key(usage, YES);
    usleep(12000);
    key(usage, NO);
    if (shift) { usleep(8000); key(0xE1, NO); }
    return sent;
}

/// Where a character is on a US keyboard: its key and whether shift is held. NO if it has none.
static BOOL keyFor(unichar c, uint32_t *usage, BOOL *shift) {
    *shift = NO;
    if (c >= 'a' && c <= 'z') { *usage = 0x04 + (c - 'a'); return YES; }
    if (c >= 'A' && c <= 'Z') { *usage = 0x04 + (c - 'A'); *shift = YES; return YES; }
    if (c >= '1' && c <= '9') { *usage = 0x1E + (c - '1'); return YES; }
    if (c == '0') { *usage = 0x27; return YES; }
    if (c == '\n') { *usage = 0x28; return YES; }
    if (c == '\b') { *usage = 0x2A; return YES; }
    if (c == '\t') { *usage = 0x2B; return YES; }
    if (c == ' ') { *usage = 0x2C; return YES; }
    // Each key from minus to slash, plain and shifted; then the digits' shifted row.
    NSString *plain = @"-=[]\\ ;'`,./", *shifted = @"_+{}| :\"~<>?", *digits = @"!@#$%^&*()";
    NSUInteger at = [plain rangeOfString:[NSString stringWithCharacters:&c length:1]].location;
    if (at != NSNotFound && c != ' ') { *usage = 0x2D + (uint32_t)at; return YES; }
    at = [shifted rangeOfString:[NSString stringWithCharacters:&c length:1]].location;
    if (at != NSNotFound && c != ' ') { *usage = 0x2D + (uint32_t)at; *shift = YES; return YES; }
    at = [digits rangeOfString:[NSString stringWithCharacters:&c length:1]].location;
    if (at != NSNotFound) { *usage = 0x1E + (uint32_t)at; *shift = YES; return YES; }
    return NO;
}

/// Does "type <base64> [seconds]" or "key <name>"; NO if it couldn't be (a character no US
/// keyboard has: nothing is typed).
static BOOL keys(NSArray<NSString *> *words) {
    if (words.count < 2) return NO;
    if ([words[0] isEqualToString:@"key"]) {
        NSDictionary *named = @{ @"return": @0x28, @"escape": @0x29, @"delete": @0x2A, @"tab": @0x2B, @"space": @0x2C,
                                 @"right": @0x4F, @"left": @0x50, @"down": @0x51, @"up": @0x52 };
        NSNumber *usage = named[words[1]];
        return usage && press(usage.unsignedIntValue, NO);
    }
    NSData *data = [[NSData alloc] initWithBase64EncodedString:words[1] options:0];
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (!text.length) return NO;
    double apart = words.count > 2 ? MIN(1.0, MAX(0.01, words[2].doubleValue)) : 0.06;
    uint32_t usage; BOOL shift;
    for (NSUInteger i = 0; i < text.length; i++) if (!keyFor([text characterAtIndex:i], &usage, &shift)) return NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        keyFor([text characterAtIndex:i], &usage, &shift);
        if (!press(usage, shift)) return NO;
        usleep((useconds_t)(apart * 1e6));
    }
    return YES;
}

// MARK: What's on screen

/// The app in front's elements as VoiceOver reads them (AXRuntime's explorer elements), as one
/// line of JSON; nil if it can't be read.
static NSString *tree(void) {
    static BOOL loaded;
    if (!loaded) loaded = dlopen("/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime", RTLD_NOW) != NULL;
    Class Element = NSClassFromString(@"AXElement");
    if (!loaded || !Element) return nil;
    // Apps only publish what's on screen to accessibility clients while app accessibility and
    // automation are on. A Simulator that VoiceOver, Xcode's inspector or a test tool never
    // touched has them off, and then no app is ever listed: turned on here, once.
    static BOOL switchedOn;
    if (!switchedOn) {
        switchedOn = YES;
        void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
        void (*app)(int) = ax ? (void (*)(int))dlsym(ax, "_AXSApplicationAccessibilitySetEnabled") : NULL;
        void (*automation)(int) = ax ? (void (*)(int))dlsym(ax, "_AXSAutomationSetEnabled") : NULL;
        int (*isOn)(void) = ax ? (int (*)(void))dlsym(ax, "_AXSApplicationAccessibilityEnabled") : NULL;
        if (getenv("DUO_POSE_DEBUG")) fprintf(stderr, "ax %p app %p automation %p on %d\n", ax, app, automation, isOn ? isOn() : -1);
        if (isOn && !isOn()) {
            if (app) app(1);
            if (automation) automation(1);
            // (Apps hear of it and start answering within moments.)
            usleep(800000);
        }
    }
    id system = ((id (*)(id, SEL))objc_msgSend)(Element, NSSelectorFromString(@"systemApplication"));
    NSArray *apps = [system valueForKey:@"currentApplications"];
    id app = apps.firstObject;
    if (!app) return nil;
    CGRect (*frameOf)(id, SEL) = (CGRect (*)(id, SEL))objc_msgSend;
    CGRect screen = frameOf(app, NSSelectorFromString(@"frame"));
    if (screen.size.width < 1 || screen.size.height < 1) return nil;
    NSMutableArray *elements = [NSMutableArray new];
    int below = 0;
    for (id e in [app valueForKey:@"explorerElements"] ?: @[]) {
        CGRect f = frameOf(e, NSSelectorFromString(@"frame"));
        if (CGRectIsEmpty(CGRectIntersection(f, screen))) {
            if (CGRectGetMinY(f) >= CGRectGetMaxY(screen) - 1) below++;
            continue;
        }
        NSMutableDictionary *one = [NSMutableDictionary new];
        for (NSString *key in @[@"label", @"value"]) {
            id text = [e valueForKey:key];
            if ([text isKindOfClass:NSString.class] && [text length]) one[key] = text;
            else if ([text isKindOfClass:NSAttributedString.class] && [text length]) one[key] = [text string];
        }
        id ident = [e valueForKey:@"axIdentifier"];
        if ([ident isKindOfClass:NSString.class] && [ident length]) one[@"id"] = ident;
        one[@"traits"] = @([[e valueForKey:@"traits"] unsignedLongLongValue]);
        double (^r)(double) = ^(double v) { return round(v * 10000) / 10000; };
        one[@"frame"] = @[@(r((f.origin.x - screen.origin.x) / screen.size.width)), @(r((f.origin.y - screen.origin.y) / screen.size.height)),
                          @(r(f.size.width / screen.size.width)), @(r(f.size.height / screen.size.height))];
        [elements addObject:one];
    }
    id bundle = [app valueForKey:@"bundleId"];
    NSDictionary *all = @{ @"app": [bundle isKindOfClass:NSString.class] ? bundle : @"",
                           @"width": @(screen.size.width), @"height": @(screen.size.height), @"elements": elements,
                           @"below": @(below) };
    NSData *json = [NSJSONSerialization dataWithJSONObject:all options:0 error:nil];
    return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

static double unit(NSString *word) { return MIN(1.0, MAX(0.0, word.doubleValue)); }

/// Does "tap …", "swipe …" or "hold …"; NO if it couldn't be.
static BOOL touch(NSArray<NSString *> *words) {
    NSString *what = words[0];
    // The screen's touchscreen made ready, so its first touch isn't late.
    if ([what isEqualToString:@"warm"]) return words.count == 2 && touchscreen(words[1]) != nil;
    BOOL tap = [what isEqualToString:@"tap"], hold = [what isEqualToString:@"hold"];
    if (words.count < (tap ? 4 : hold ? 5 : 7)) return NO;
    id screen = touchscreen(words[1]);
    if (!screen) return NO;
    double x = unit(words[2]), y = unit(words[3]);
    if (tap) return draw(screen, x, y, x, y, 0.07, NO);
    if (hold) return draw(screen, x, y, x, y, MIN(30.0, MAX(0.05, words[4].doubleValue)), NO);
    BOOL flick = words.count > 7 && [words[7] isEqualToString:@"flick"];
    return draw(screen, x, y, unit(words[4]), unit(words[5]), MIN(30.0, MAX(0.05, words[6].doubleValue)), flick);
}

/// Does "hinge 120", "orient landscape-left" or a touch; NO if that's none of them or it
/// couldn't be sent.
static BOOL run(NSArray<NSString *> *words) {
    if ([@[@"tap", @"swipe", @"hold", @"warm"] containsObject:words.firstObject ?: @""]) return touch(words);
    if ([@[@"type", @"key"] containsObject:words.firstObject ?: @""]) return keys(words);
    if (words.count != 2) return NO;
    if ([words[0] isEqualToString:@"hinge"]) {
        return post(@"hinge-slider-control", @"range", @(MIN(180.0, MAX(0.0, words[1].doubleValue))));
    }
    if ([words[0] isEqualToString:@"orient"]) {
        NSArray *known = @[@"portrait", @"pud", @"landscape-left", @"landscape-right", @"faceup", @"facedown"];
        return [known containsObject:words[1]] && post(@"orientation-picker-control", @"enum", words[1]);
    }
    return NO;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: duo-pose hinge <0-180> | orient <orientation> | tap <screen> <x> <y> | swipe <screen> <x1> <y1> <x2> <y2> <seconds> [flick] | hold <screen> <x> <y> <seconds> | serve\n");
            exit(2);
        }
        if (!strcmp(argv[1], "tree")) {
            NSString *found = tree();
            if (!found) { fprintf(stderr, "nothing to read\n"); exit(1); }
            printf("%s\n", found.UTF8String);
            exit(0);
        }
        dlopen("/System/Library/PrivateFrameworks/HID.framework/HID", RTLD_NOW);
        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        createEvent = dlsym(iokit, "IOHIDEventCreateVendorDefinedEvent");
        serialize = dlsym(iokit, "IOCFSerialize");
        createHand = dlsym(iokit, "IOHIDEventCreateDigitizerEvent");
        createFinger = dlsym(iokit, "IOHIDEventCreateDigitizerFingerEvent");
        appendEvent = dlsym(iokit, "IOHIDEventAppendEvent");
        setInteger = dlsym(iokit, "IOHIDEventSetIntegerValue");
        createKey = dlsym(iokit, "IOHIDEventCreateKeyboardEvent");
        Service = NSClassFromString(@"HIDVirtualEventService");
        if (!createEvent || !serialize || !Service) {
            fprintf(stderr, "this simulator can't be posed from here\n");
            exit(1);
        }
        service = openService(@{ @"PrimaryUsagePage": @(kPage), @"PrimaryUsage": @(kUsage),
                          @"DeviceUsagePairs": @[@{ @"DeviceUsagePage": @(kPage), @"DeviceUsage": @(kUsage) }],
                          @"Transport": @"Virtual", @"Product": @"Orbito pose" }, "app.orbito.duo-pose");
        if (!service) {
            fprintf(stderr, "the simulator didn't take the pose service\n");
            exit(1);
        }
        // (Left by `exit`, never by returning: the service aborts if it's released while active.)
        if (strcmp(argv[1], "serve")) {
            NSMutableArray *words = [NSMutableArray new];
            for (int i = 1; i < argc; i++) [words addObject:@(argv[i])];
            BOOL ok = run(words);
            if (!ok) fprintf(stderr, "not sent\n");
            // The event is handed over on another thread: give it a moment before leaving.
            usleep(200000);
            exit(ok ? 0 : 1);
        }
        printf("ready\n");
        fflush(stdout);
        char line[8192];
        while (fgets(line, sizeof line, stdin)) {
            NSString *text = [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!text.length) continue;
            if ([text isEqualToString:@"tree"]) {
                NSString *found = tree();
                if (found) printf("tree %s\n", found.UTF8String);
                printf("%s tree\n", found ? "ok" : "error");
                fflush(stdout);
                continue;
            }
            printf("%s %s\n", run([text componentsSeparatedByString:@" "]) ? "ok" : "error", text.UTF8String);
            fflush(stdout);
        }
        usleep(200000);
        exit(0);
    }
}
