// Bridge Connector (WING Lamp Bridge) menu bar app, for the audio MacBook.
// A switch and status lights for the wing-lamp-bridge LaunchAgent. The agent does the
// forwarding and restarts itself; this app only installs it, turns it on and off, and shows
// what it reads from the bridge's status.json.
//
// On: launchctl enable + bootstrap. Off: launchctl bootout (the bridge sends lamp OFF as it
// stops). Off lasts until it's switched on again or the Mac logs in again: the bridge is
// always on at login.
//
// Testing: WLB_TEST_ROOT=/some/dir runs everything under that folder with ".test" labels and
// virtual port names, so it never touches the real install. --dump-menu prints the menu and quits.
#import <Cocoa/Cocoa.h>
#include <signal.h>
#include <sys/xattr.h>

static NSString *const kLabelBase = @"com.livecue.winglampbridge";

@interface App : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property NSStatusItem *item;
@property NSMenu *menu;
@property NSSwitch *toggle;
@property NSTextField *headLabel;
@property NSView *headView;   // kept here: a subview does not keep its superview alive
@property NSString *label, *menuLabel, *supportDir, *agentsDir, *logPath, *statusPath, *binPath;
@property NSArray<NSString *> *bridgeArgs;
@property BOOL testMode, flashing;
@property NSString *flashResult;
@property NSTimer *timer;
@end

@implementation App

#pragma mark Paths and launchctl

- (void)setUpPaths {
    NSString *root = NSProcessInfo.processInfo.environment[@"WLB_TEST_ROOT"];
    self.testMode = root.length > 0;
    NSString *lib = self.testMode ? root : [NSHomeDirectory() stringByAppendingPathComponent:@"Library"];
    self.label = self.testMode ? [kLabelBase stringByAppendingString:@".test"] : kLabelBase;
    self.menuLabel = [self.label stringByAppendingString:@".menu"];
    self.supportDir = [lib stringByAppendingPathComponent:@"Application Support/WINGLampBridge"];
    self.agentsDir = [lib stringByAppendingPathComponent:@"LaunchAgents"];
    self.logPath = [lib stringByAppendingPathComponent:@"Logs/WINGLampBridge.log"];
    self.statusPath = [self.supportDir stringByAppendingPathComponent:@"status.json"];
    self.binPath = [self.supportDir stringByAppendingPathComponent:@"wing-lamp-bridge"];
    NSMutableArray *args = [NSMutableArray arrayWithObject:self.binPath];
    if (self.testMode) [args addObjectsFromArray:@[@"--source", @"LCBTEST-SRC", @"--dest", @"LCBTEST,DST"]];
    [args addObjectsFromArray:@[@"--status", self.statusPath]];
    self.bridgeArgs = args;
}

- (NSString *)plistPath:(NSString *)label { return [self.agentsDir stringByAppendingPathComponent:[label stringByAppendingString:@".plist"]]; }
- (NSString *)domain { return [NSString stringWithFormat:@"gui/%d", getuid()]; }
- (NSString *)target { return [NSString stringWithFormat:@"%@/%@", [self domain], self.label]; }

- (int)launchctl:(NSArray<NSString *> *)args {
    NSTask *t = [NSTask new];
    t.launchPath = @"/bin/launchctl"; t.arguments = args;
    t.standardOutput = NSFileHandle.fileHandleWithNullDevice; t.standardError = NSFileHandle.fileHandleWithNullDevice;
    @try { [t launch]; [t waitUntilExit]; } @catch (NSException *e) { return -1; }
    return t.terminationStatus;
}

- (BOOL)bridgeLoaded { return [self launchctl:@[@"print", [self target]]] == 0; }

- (void)bridgeOn {
    [self launchctl:@[@"enable", [self target]]];
    if (![self bridgeLoaded]) [self launchctl:@[@"bootstrap", [self domain], [self plistPath:self.label]]];
}

- (void)bridgeOff { [self launchctl:@[@"bootout", [self target]]]; }

#pragma mark Install

// Writes data only if it differs. Returns YES if the file changed.
- (BOOL)write:(NSData *)data to:(NSString *)path {
    if ([[NSData dataWithContentsOfFile:path] isEqualToData:data]) return NO;
    return [data writeToFile:path atomically:YES];
}

- (NSData *)plist:(NSDictionary *)d {
    return [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}

// Copies the bundled bridge into Application Support and writes both LaunchAgents.
// Replaces an older bridge (1.0/1.1 from the .command installer) in place.
- (NSString *)install {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *d in @[self.supportDir, self.agentsDir, self.logPath.stringByDeletingLastPathComponent])
        [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *bundled = [NSBundle.mainBundle pathForResource:@"wing-lamp-bridge" ofType:nil];
    if (!bundled) return @"The bridge program is missing from this app. Download the zip again.";
    BOOL changed = NO;
    if (![fm contentsEqualAtPath:bundled andPath:self.binPath]) {
        [fm removeItemAtPath:self.binPath error:nil];
        NSError *err;
        if (![fm copyItemAtPath:bundled toPath:self.binPath error:&err]) return err.localizedDescription;
        removexattr(self.binPath.fileSystemRepresentation, "com.apple.quarantine", 0);
        changed = YES;
    }

    NSDictionary *bridge = @{@"Label": self.label, @"ProgramArguments": self.bridgeArgs,
        @"RunAtLoad": @YES, @"KeepAlive": @YES, @"ThrottleInterval": @5, @"ProcessType": @"Interactive",
        @"StandardOutPath": self.logPath, @"StandardErrorPath": self.logPath};
    changed |= [self write:[self plist:bridge] to:[self plistPath:self.label]];

    // Opens this app at every login so the menu icon is there. Not loaded now: this copy is already running.
    if (!self.testMode) {
        NSDictionary *menu = @{@"Label": self.menuLabel, @"ProgramArguments": @[NSBundle.mainBundle.executablePath],
            @"RunAtLoad": @YES, @"LimitLoadToSessionType": @"Aqua", @"ProcessType": @"Interactive"};
        [self write:[self plist:menu] to:[self plistPath:self.menuLabel]];
    }

    if (changed && [self bridgeLoaded]) [self bridgeOff];
    if (changed || ![fm fileExistsAtPath:self.statusPath]) [self bridgeOn];  // always on unless switched off
    return nil;
}

- (void)uninstall:(id)sender {
    NSAlert *a = [NSAlert new];
    a.messageText = @"Remove Bridge Connector from this Mac?";
    a.informativeText = @"The bridge stops (lamp OFF is sent) and won't start at login. The log is kept. Drag the app to the Trash afterwards.";
    [a addButtonWithTitle:@"Remove"]; [a addButtonWithTitle:@"Cancel"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([a runModal] != NSAlertFirstButtonReturn) return;
    [self bridgeOff];
    [self launchctl:@[@"bootout", [NSString stringWithFormat:@"%@/%@", [self domain], self.menuLabel]]];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtPath:[self plistPath:self.label] error:nil];
    [fm removeItemAtPath:[self plistPath:self.menuLabel] error:nil];
    [fm removeItemAtPath:self.supportDir error:nil];
    [NSApp terminate:nil];
}

#pragma mark Status

- (NSDictionary *)status {
    NSData *d = [NSData dataWithContentsOfFile:self.statusPath];
    NSDictionary *s = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if (![s isKindOfClass:NSDictionary.class]) return nil;
    double age = NSDate.date.timeIntervalSince1970 - [s[@"updated"] doubleValue];
    if (age > 8 || kill([s[@"pid"] intValue], 0) != 0) return nil;  // stale: bridge not running
    return s;
}

static NSString *ago(long t) {
    long s = (long)NSDate.date.timeIntervalSince1970 - t;
    if (s < 60) return [NSString stringWithFormat:@"%ld s ago", MAX(s, 0L)];
    if (s < 3600) return [NSString stringWithFormat:@"%ld min ago", s / 60];
    return [NSString stringWithFormat:@"%ld h ago", s / 3600];
}

static NSString *clock_(long t) {
    NSDateFormatter *f = [NSDateFormatter new]; f.timeStyle = NSDateFormatterMediumStyle; f.dateStyle = NSDateFormatterNoStyle;
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}

// 0 = off/grey, 1 = good/green, 2 = warning/orange
- (NSMenuItem *)row:(NSString *)text detail:(NSString *)detail state:(int)state {
    NSColor *c = state == 1 ? NSColor.systemGreenColor : state == 2 ? NSColor.systemOrangeColor : NSColor.systemGrayColor;
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:@"●  " attributes:@{NSForegroundColorAttributeName: c}];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{NSForegroundColorAttributeName: NSColor.labelColor, NSFontAttributeName: [NSFont menuFontOfSize:0]}]];
    if (detail.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:[@"   " stringByAppendingString:detail]
        attributes:@{NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSFontAttributeName: [NSFont menuFontOfSize:0]}]];
    NSMenuItem *i = [NSMenuItem new]; i.attributedTitle = s; i.enabled = YES;
    return i;
}

- (BOOL)autoLoginOn {
    CFPropertyListRef v = CFPreferencesCopyValue(CFSTR("autoLoginUser"), CFSTR("/Library/Preferences/com.apple.loginwindow"),
                                                 kCFPreferencesAnyUser, kCFPreferencesCurrentHost);
    if (!v) v = CFPreferencesCopyAppValue(CFSTR("autoLoginUser"), CFSTR("/Library/Preferences/com.apple.loginwindow"));
    BOOL on = v != NULL; if (v) CFRelease(v);
    return on;
}

- (void)updateIcon {
    NSDictionary *s = [self status];
    BOOL healthy = s && [s[@"wingSeen"] boolValue] && [s[@"networkInputs"] intValue] > 0;
    NSString *name = !s ? @"lightbulb.slash" : healthy ? @"lightbulb.fill" : @"exclamationmark.triangle";
    NSImage *img = [NSImage imageWithSystemSymbolName:name accessibilityDescription:@"Bridge Connector"];
    img.template = YES;
    self.item.button.image = img;
    self.item.button.toolTip = !s ? @"Bridge Connector is off" : healthy ? @"Bridge Connector is on" : @"Bridge Connector is on, but something is missing";
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    BOOL loaded = [self bridgeLoaded];
    NSDictionary *s = [self status];
    self.toggle.state = loaded ? NSControlStateValueOn : NSControlStateValueOff;
    self.headLabel.stringValue = s ? [NSString stringWithFormat:@"Bridge Connector %@", s[@"version"]] : @"Bridge Connector";
    NSMenuItem *head = [NSMenuItem new]; head.view = self.headView; [menu addItem:head];

    if (!loaded) {
        [menu addItem:[self row:@"Bridge is off" detail:@"the lamp won't follow cues" state:0]];
        [menu addItem:[self row:@"Turns back on at the next login" detail:@"" state:0]];
    } else if (!s) {
        [menu addItem:[self row:@"Starting…" detail:@"if this stays, open the log" state:2]];
    } else {
        long heard = [s[@"lastHeard"] longValue];
        NSString *net = [s[@"networkName"] length] ? s[@"networkName"] : @"Network session";
        if ([s[@"networkInputs"] intValue] == 0)
            [menu addItem:[self row:@"Network session not found" detail:@"check Audio MIDI Setup" state:2]];
        else if (heard && NSDate.date.timeIntervalSince1970 - heard < 30)
            [menu addItem:[self row:[@"Stage Mac · " stringByAppendingString:net] detail:[@"heard " stringByAppendingString:ago(heard)] state:1]];
        else
            [menu addItem:[self row:[net stringByAppendingString:@" open"] detail:heard ? [@"last heard " stringByAppendingString:ago(heard)] : @"nothing heard yet" state:2]];
        if ([s[@"wingSeen"] boolValue])
            [menu addItem:[self row:s[@"wingName"] detail:@"seen over USB" state:1]];
        else
            [menu addItem:[self row:@"WING Port 4 not found" detail:@"check the USB cable" state:2]];
        int lamp = [s[@"lastLamp"] intValue];
        NSString *last = lamp < 0 ? @"No lamp cues yet" : [NSString stringWithFormat:@"Last lamp: %@ at %@", lamp ? @"ON" : @"OFF", clock_([s[@"lastLampAt"] longValue])];
        NSMenuItem *li = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@   (%@ since start)", last, s[@"lampCommands"]] action:nil keyEquivalent:@""];
        [menu addItem:li];
    }
    if (!self.testMode && ![self autoLoginOn]) {
        NSMenuItem *w = [self row:@"Automatic login is off" detail:@"after a restart, someone must log in" state:2];
        w.action = @selector(openUsers:); w.target = self; [menu addItem:w];
    }

    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *f = [[NSMenuItem alloc] initWithTitle:self.flashing ? @"Flashing…" : (self.flashResult ?: @"Flash lamp for 3 seconds")
                                               action:self.flashing ? nil : @selector(flash:) keyEquivalent:@""];
    f.target = self; [menu addItem:f];
    NSMenuItem *log = [[NSMenuItem alloc] initWithTitle:@"Open log…" action:@selector(openLog:) keyEquivalent:@""]; log.target = self; [menu addItem:log];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *un = [[NSMenuItem alloc] initWithTitle:@"Uninstall…" action:@selector(uninstall:) keyEquivalent:@""]; un.target = self; [menu addItem:un];
    [menu addItem:[[NSMenuItem alloc] initWithTitle:@"Quit menu (bridge keeps running)" action:@selector(terminate:) keyEquivalent:@"q"]];
}

#pragma mark Actions

- (void)toggled:(NSSwitch *)sw {
    if (sw.state == NSControlStateValueOn) [self bridgeOn]; else [self bridgeOff];
    [self.menu cancelTracking];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self updateIcon]; });
}

- (void)flash:(id)sender {
    self.flashing = YES; self.flashResult = nil;
    NSTask *t = [NSTask new];
    t.launchPath = self.binPath;
    t.arguments = self.testMode ? @[@"--dest", @"LCBTEST,DST", @"--flash"] : @[@"--flash"];
    t.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    t.terminationHandler = ^(NSTask *task) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.flashing = NO;
            self.flashResult = task.terminationStatus == 0 ? @"Flash sent. Flash again" : @"Flash failed: WING not found. Try again";
        });
    };
    @try { [t launch]; } @catch (NSException *e) { self.flashing = NO; self.flashResult = @"Flash failed: bridge not installed"; }
}

- (void)openLog:(id)sender {
    [[NSWorkspace sharedWorkspace] openFile:self.logPath withApplication:@"Console"];
}

- (void)openUsers:(id)sender {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preferences.users"]];
}

#pragma mark Launch

- (void)fail:(NSString *)msg {
    NSAlert *a = [NSAlert new]; a.messageText = @"Bridge Connector"; a.informativeText = msg;
    [NSApp activateIgnoringOtherApps:YES]; [a runModal]; [NSApp terminate:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    [self setUpPaths];
    if ([NSBundle.mainBundle.bundlePath containsString:@"/AppTranslocation/"])
        { [self fail:@"Move Bridge Connector to the Applications folder first, then open it from there."]; return; }
    NSString *err = [self install];
    if (err) { [self fail:err]; return; }

    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 34)];
    self.headLabel = [NSTextField labelWithString:@"Bridge Connector"];
    self.headLabel.font = [NSFont boldSystemFontOfSize:13];
    self.headLabel.frame = NSMakeRect(14, 8, 220, 18);
    self.toggle = [NSSwitch new];
    self.toggle.frame = NSMakeRect(240, 5, 46, 24);
    self.toggle.target = self; self.toggle.action = @selector(toggled:);
    [v addSubview:self.headLabel]; [v addSubview:self.toggle];
    self.headView = v;

    self.menu = [NSMenu new]; self.menu.delegate = self; self.menu.autoenablesItems = NO;
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    self.item.menu = self.menu;
    [self updateIcon];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) { [self updateIcon]; }];

    if ([NSProcessInfo.processInfo.arguments containsObject:@"--dump-menu"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self menuNeedsUpdate:self.menu];
            printf("icon: %s\nswitch: %s\n", self.item.button.toolTip.UTF8String, self.toggle.state ? "on" : "off");
            for (NSMenuItem *i in self.menu.itemArray)
                printf("  %s\n", i.isSeparatorItem ? "----" : i.view ? [self.headLabel.stringValue UTF8String] : (i.attributedTitle.string ?: i.title).UTF8String);
            fflush(stdout);
            [NSApp terminate:nil];
        });
    }
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = NSApplicationActivationPolicyAccessory;
        App *d = [App new]; app.delegate = d;
        [app run];
    }
    return 0;
}
