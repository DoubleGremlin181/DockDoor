// Reports what an integration test can rely on in this session: permissions,
// displays, whether events can be tapped and posted, whether the screen is locked.
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventKeyDown) { (*(int *)info)++; }
    return event;
}

int main(void) {
    @autoreleasepool {
        printf("accessibility trusted: %d\n", AXIsProcessTrusted());
        printf("screen capture access: %d\n", CGPreflightScreenCaptureAccess());
        printf("listen event access: %d\n", CGPreflightListenEventAccess());
        printf("post event access: %d\n", CGPreflightPostEventAccess());

        NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
        printf("session: %s\n", session.description.UTF8String);

        for (NSScreen *screen in NSScreen.screens) {
            printf("screen %s %s scale %.0f\n", screen.localizedName.UTF8String, NSStringFromRect(screen.frame).UTF8String, screen.backingScaleFactor);
        }

        int keyDowns = 0;
        CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                                             CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventFlagsChanged), tapCallback, &keyDowns);
        printf("active event tap created: %d\n", tap != NULL);
        if (tap) {
            CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
            CGEventRef down = CGEventCreateKeyboardEvent(NULL, 0x7A /* F1 */, true);
            CGEventRef up = CGEventCreateKeyboardEvent(NULL, 0x7A, false);
            CGEventPost(kCGHIDEventTap, down);
            CGEventPost(kCGHIDEventTap, up);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false);
            printf("posted key seen by tap: %d\n", keyDowns);
        }

        AXUIElementRef systemWide = AXUIElementCreateSystemWide();
        CFTypeRef focused = NULL;
        AXError error = AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute, &focused);
        printf("AX focused application query: %d\n", error);

        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
        for (NSDictionary *window in windows) {
            if ([window[(id)kCGWindowLayer] intValue] != 0) continue;
            printf("window %s \"%s\" %s\n", [window[(id)kCGWindowOwnerName] description].UTF8String,
                   [window[(id)kCGWindowName] description].UTF8String, [window[(id)kCGWindowBounds] description].UTF8String);
        }
        printf("frontmost: %s\n", NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.UTF8String);
    }
    return 0;
}
