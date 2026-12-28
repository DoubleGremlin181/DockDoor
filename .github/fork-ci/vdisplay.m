// vdisplay WIDTH HEIGHT [SERIAL] — attaches a virtual display for as long as
// the process lives, standing in for plugging in a monitor. Prints
// "display <id>" once attached; exits (unplugging it) on SIGTERM or when
// stdin closes.
#import "CGVirtualDisplayPrivate.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: vdisplay WIDTH HEIGHT [SERIAL]\n");
            return 2;
        }
        unsigned int width = (unsigned int)atoi(argv[1]);
        unsigned int height = (unsigned int)atoi(argv[2]);
        unsigned int serial = argc > 3 ? (unsigned int)atoi(argv[3]) : 1;

        CGVirtualDisplayDescriptor *descriptor = [[CGVirtualDisplayDescriptor alloc] init];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = [NSString stringWithFormat:@"DockDoor Test %u", serial];
        descriptor.maxPixelsWide = width;
        descriptor.maxPixelsHigh = height;
        descriptor.sizeInMillimeters = CGSizeMake(width * 0.28, height * 0.28);
        descriptor.vendorID = 0xD0C0;
        descriptor.productID = 0xD00D;
        descriptor.serialNum = serial;

        CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:descriptor];
        if (!display) {
            fprintf(stderr, "CGVirtualDisplay could not be created\n");
            return 1;
        }
        CGVirtualDisplaySettings *settings = [[CGVirtualDisplaySettings alloc] init];
        settings.hiDPI = 0;
        settings.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:width height:height refreshRate:60]];
        if (![display applySettings:settings]) {
            fprintf(stderr, "virtual display settings were refused\n");
            return 1;
        }
        printf("display %u\n", display.displayID);
        fflush(stdout);

        dispatch_source_t term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        signal(SIGTERM, SIG_IGN);
        dispatch_source_set_event_handler(term, ^{ exit(0); });
        dispatch_resume(term);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            char buffer[64];
            while (read(STDIN_FILENO, buffer, sizeof buffer) > 0) {}
            exit(0);
        });
        [[NSApplication sharedApplication] run];
    }
    return 0;
}
