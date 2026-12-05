// duo-pose: moves a foldable iOS Simulator's hinge and turns it, from inside the simulator.
//
// Orbito runs it with `xcrun simctl spawn <udid> duo-pose serve` while it records an iPhone Duo,
// and writes it a line for each pose its buttons ask for. No command of Xcode's moves the hinge;
// the simulator takes it from the same event its own window's hinge slider sends: a
// vendor-defined HID event carrying a small dictionary, which this posts through a virtual HID
// service. Built for the iOS Simulator by scripts/build-duo-pose.sh.
//
//   duo-pose hinge <0-180>          the hinge angle: 0 closed, 180 open flat
//   duo-pose orient <orientation>   portrait, pud, landscape-left, landscape-right, faceup, facedown
//   duo-pose serve                  the same two, a line each on standard input, until it closes

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/message.h>

// The simulator's own controls' service: its usage page and usage.
static const uint32_t kPage = 0xFF61, kUsage = 91;
static NSDictionary *properties;
static dispatch_semaphore_t opened;

/// What the HID event system asks of a virtual service: its properties, and nothing more.
@interface PoseService : NSObject
@end

@implementation PoseService
- (BOOL)setProperty:(id)value forKey:(NSString *)key forService:(id)service {
    if ([key isEqualToString:@"DeviceOpenedByEventSystem"]) dispatch_semaphore_signal(opened);
    return YES;
}
- (id)propertyForKey:(NSString *)key forService:(id)service { return properties[key]; }
- (id)copyEventMatching:(NSDictionary *)matching forService:(id)service { return nil; }
- (BOOL)setOutputEvent:(id)event forService:(id)service { return NO; }
- (void)notification:(NSInteger)type withProperty:(NSDictionary *)property forService:(id)service {}
@end

static id service;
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

/// Does "hinge 120" or "orient landscape-left"; NO if that's neither or it couldn't be sent.
static BOOL run(NSArray<NSString *> *words) {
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
            fprintf(stderr, "usage: duo-pose hinge <0-180> | orient <orientation> | serve\n");
            exit(2);
        }
        dlopen("/System/Library/PrivateFrameworks/HID.framework/HID", RTLD_NOW);
        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        createEvent = dlsym(iokit, "IOHIDEventCreateVendorDefinedEvent");
        serialize = dlsym(iokit, "IOCFSerialize");
        Class Service = NSClassFromString(@"HIDVirtualEventService");
        if (!createEvent || !serialize || !Service) {
            fprintf(stderr, "this simulator can't be posed from here\n");
            exit(1);
        }
        properties = @{ @"PrimaryUsagePage": @(kPage), @"PrimaryUsage": @(kUsage),
                        @"DeviceUsagePairs": @[@{ @"DeviceUsagePage": @(kPage), @"DeviceUsage": @(kUsage) }],
                        @"Transport": @"Virtual", @"Product": @"Orbito pose" };
        opened = dispatch_semaphore_create(0);
        PoseService *delegate = [PoseService new];
        service = [Service new];
        ((void (*)(id, SEL, id))objc_msgSend)(service, NSSelectorFromString(@"setDispatchQueue:"), dispatch_queue_create("app.orbito.duo-pose", NULL));
        ((void (*)(id, SEL, id))objc_msgSend)(service, NSSelectorFromString(@"setDelegate:"), delegate);
        ((void (*)(id, SEL))objc_msgSend)(service, NSSelectorFromString(@"activate"));
        if (dispatch_semaphore_wait(opened, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC))) {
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
        char line[256];
        while (fgets(line, sizeof line, stdin)) {
            NSString *text = [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!text.length) continue;
            printf("%s %s\n", run([text componentsSeparatedByString:@" "]) ? "ok" : "error", text.UTF8String);
            fflush(stdout);
        }
        usleep(200000);
        exit(0);
    }
}
