// Draws the Bridge Connector app icon (the "Graphite" design) and writes app/AppIcon.icns.
// Run from tools/WINGLampBridge:  sh app/make-icon.sh
// Mark: a bridge deck and arch (green, the "running" light) with two Wi-Fi arcs above it.
#import <Cocoa/Cocoa.h>

static NSColor *hex(unsigned v) {
    return [NSColor colorWithSRGBRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1];
}

// Coordinates are the 1024 design grid with y pointing down, as in the concept sheet.
static void drawIcon(CGContextRef cg, CGFloat px) {
    CGContextScaleCTM(cg, px / 1024.0, -px / 1024.0);
    CGContextTranslateCTM(cg, 0, -1024);
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];

    NSRect tile = NSMakeRect(100, 100, 824, 824);
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:tile xRadius:185 yRadius:185];

    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowOffset = NSMakeSize(0, 14);  // flipped context: positive is down
    sh.shadowBlurRadius = 36;
    sh.shadowColor = [NSColor colorWithWhite:0 alpha:.3];
    [sh set];
    [hex(0x121316) setFill]; [shape fill];
    [NSGraphicsContext restoreGraphicsState];

    NSGradient *g = [[NSGradient alloc] initWithStartingColor:hex(0x2a2c31) endingColor:hex(0x121316)];
    [g drawInBezierPath:shape angle:90];  // flipped: 90 runs top to bottom

    NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(tile, 1, 1) xRadius:184 yRadius:184];
    edge.lineWidth = 2; [[NSColor colorWithWhite:1 alpha:.1] setStroke]; [edge stroke];

    NSPoint c = NSMakePoint(512, 690);
    void (^arc)(CGFloat, CGFloat, NSColor *) = ^(CGFloat r, CGFloat half, NSColor *col) {
        NSBezierPath *p = [NSBezierPath bezierPath];
        // flipped y: angles run clockwise on screen, so 270 points straight up
        [p appendBezierPathWithArcWithCenter:c radius:r startAngle:270 - half endAngle:270 + half clockwise:NO];
        p.lineWidth = 46; p.lineCapStyle = NSLineCapStyleRound;
        [col setStroke]; [p stroke];
    };
    NSBezierPath *deck = [NSBezierPath bezierPath];
    [deck moveToPoint:NSMakePoint(262, 690)]; [deck lineToPoint:NSMakePoint(762, 690)];
    deck.lineWidth = 46; deck.lineCapStyle = NSLineCapStyleRound;
    [NSColor.whiteColor setStroke]; [deck stroke];
    arc(150, 90, hex(0x34d27a));
    arc(245, 50, NSColor.whiteColor);
    arc(340, 50, NSColor.whiteColor);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSString *dir = argc > 1 ? @(argv[1]) : @"AppIcon.iconset";
        [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        struct { int pt, scale; } sizes[] = {{16,1},{16,2},{32,1},{32,2},{128,1},{128,2},{256,1},{256,2},{512,1},{512,2}};
        for (int i = 0; i < 10; i++) {
            int px = sizes[i].pt * sizes[i].scale;
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:px pixelsHigh:px
                bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
            [NSGraphicsContext saveGraphicsState];
            drawIcon(ctx.CGContext, px);
            [NSGraphicsContext restoreGraphicsState];
            NSString *name = sizes[i].scale == 1 ? [NSString stringWithFormat:@"icon_%dx%d.png", sizes[i].pt, sizes[i].pt]
                                                 : [NSString stringWithFormat:@"icon_%dx%d@2x.png", sizes[i].pt, sizes[i].pt];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES];
        }
    }
    return 0;
}
