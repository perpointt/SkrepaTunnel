//go:build darwin

#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <stdlib.h>
#include <string.h>

extern int goDarwinNeedsStopOnQuit(void);
extern void goDarwinToggleVPN(void);
extern void goDarwinToggleKS(void);
extern void goDarwinEmergencyReset(void);
extern void goDarwinStopBeforeQuit(void);

static NSString *const kSkrepaShowNotification = @"local.skrepatunnel.show";

@interface SkrepaAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) NSString *initialURL;
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSMenuItem *statusHeaderItem;
@property (nonatomic, strong) NSMenuItem *vpnToggleItem;
@property (nonatomic, strong) NSMenuItem *ksToggleItem;
@property (nonatomic, assign) BOOL explicitQuit;
@end

static SkrepaAppDelegate *gDelegate = nil;

@implementation SkrepaAppDelegate

- (void)setupMainMenu {
    NSMenu *menubar = [[NSMenu alloc] init];

    // App menu
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    [menubar addItem:appMenuItem];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"SkrepaTunnel"];
    [appMenu addItemWithTitle:@"Скрыть окно" action:@selector(hideWindow:) keyEquivalent:@"w"];
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Выйти из SkrepaTunnel" action:@selector(requestExplicitQuit:) keyEquivalent:@"q"];
    quitItem.target = self;
    [appMenu addItem:quitItem];
    appMenuItem.submenu = appMenu;

    // Edit menu (enables Cmd+C, Cmd+V, Cmd+X, Cmd+A, Cmd+Z inside WKWebView)
    NSMenuItem *editMenuItem = [[NSMenuItem alloc] init];
    [menubar addItem:editMenuItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Правка"];
    [editMenu addItemWithTitle:@"Отменить" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Повторить" action:@selector(redo:) keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Вырезать" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Копировать" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Вставить" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Выбрать всё" action:@selector(selectAll:) keyEquivalent:@"a"];
    editMenuItem.submenu = editMenu;

    [NSApp setMainMenu:menubar];
}

- (void)setupTray {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    if (@available(macOS 11.0, *)) {
        NSImage *img = [NSImage imageWithSystemSymbolName:@"shield.slash" accessibilityDescription:@"SkrepaTunnel"];
        [img setTemplate:YES];
        self.statusItem.button.image = img;
    } else {
        self.statusItem.button.title = @"ST";
    }
    self.statusItem.button.toolTip = @"SkrepaTunnel — Отключено";

    NSMenu *menu = [[NSMenu alloc] init];
    self.statusHeaderItem = [[NSMenuItem alloc] initWithTitle:@"SkrepaTunnel · Отключено" action:nil keyEquivalent:@""];
    self.statusHeaderItem.enabled = NO;
    [menu addItem:self.statusHeaderItem];
    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:@"Открыть SkrepaTunnel" action:@selector(showMainWindow:) keyEquivalent:@""];
    openItem.target = self;
    [menu addItem:openItem];
    [menu addItem:[NSMenuItem separatorItem]];

    self.vpnToggleItem = [[NSMenuItem alloc] initWithTitle:@"Включить VPN" action:@selector(onMenuToggleVPN:) keyEquivalent:@""];
    self.vpnToggleItem.target = self;
    [menu addItem:self.vpnToggleItem];

    self.ksToggleItem = [[NSMenuItem alloc] initWithTitle:@"Включить Kill Switch" action:@selector(onMenuToggleKS:) keyEquivalent:@""];
    self.ksToggleItem.target = self;
    [menu addItem:self.ksToggleItem];

    NSMenuItem *resetItem = [[NSMenuItem alloc] initWithTitle:@"Восстановить сеть (сброс)" action:@selector(onMenuEmergencyReset:) keyEquivalent:@""];
    resetItem.target = self;
    [menu addItem:resetItem];

    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Выйти" action:@selector(requestExplicitQuit:) keyEquivalent:@""];
    quitItem.target = self;
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self setupMainMenu];
    [self setupTray];

    NSRect frame = NSMakeRect(0, 0, 400, 740);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                              NSWindowStyleMaskFullSizeContentView;
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:style
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"SkrepaTunnel";
    self.window.titlebarAppearsTransparent = YES;
    self.window.titleVisibility = NSWindowTitleHidden;
    self.window.movableByWindowBackground = YES;
    self.window.minSize = NSMakeSize(372, 640);
    self.window.maxSize = NSMakeSize(520, 1200);
    self.window.delegate = self;
    self.window.releasedWhenClosed = NO;
    self.window.opaque = NO;
    self.window.backgroundColor = [NSColor clearColor];

    // Native macOS vibrancy backdrop behind transparent WKWebView
    NSVisualEffectView *effectView = [[NSVisualEffectView alloc] initWithFrame:self.window.contentView.bounds];
    effectView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    effectView.state = NSVisualEffectStateFollowsWindowActiveState;
    if (@available(macOS 10.14, *)) {
        effectView.material = NSVisualEffectMaterialUnderWindowBackground;
    } else {
        effectView.material = NSVisualEffectMaterialSidebar;
    }
    [self.window.contentView addSubview:effectView];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    if (getenv("SKREPA_DEBUG") != NULL) {
        [cfg.preferences setValue:@YES forKey:@"developerExtrasEnabled"];
    }
    self.webView = [[WKWebView alloc] initWithFrame:effectView.bounds configuration:cfg];
    self.webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    [self.webView setValue:@NO forKey:@"drawsBackground"];
    [effectView addSubview:self.webView];

    NSURL *url = [NSURL URLWithString:self.initialURL];
    if (url) {
        [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
    }

    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(handleRemoteShow:)
                                                            name:kSkrepaShowNotification
                                                          object:nil];

    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)handleRemoteShow:(NSNotification *)n {
    [self showMainWindow:nil];
}

- (void)showMainWindow:(id)sender {
    if (self.window.isMiniaturized) {
        [self.window deminiaturize:nil];
    }
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)hideWindow:(id)sender {
    [self.window orderOut:nil];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if (!self.explicitQuit) {
        [self.window orderOut:nil];
        return NO;
    }
    return YES;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [self showMainWindow:nil];
    return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (self.explicitQuit) {
        return NSTerminateNow;
    }
    if (goDarwinNeedsStopOnQuit() != 0) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Выйти из SkrepaTunnel?";
        alert.informativeText = @"VPN или Kill Switch сейчас активны. При выходе они будут отключены, а сеть возвращена в обычный режим.";
        alert.alertStyle = NSAlertStyleWarning;
        [alert addButtonWithTitle:@"Остановить и выйти"];
        [alert addButtonWithTitle:@"Отмена"];
        NSModalResponse resp = [alert runModal];
        if (resp != NSAlertFirstButtonReturn) {
            return NSTerminateCancel;
        }
        goDarwinStopBeforeQuit();
    }
    self.explicitQuit = YES;
    return NSTerminateNow;
}

- (void)requestExplicitQuit:(id)sender {
    [NSApp terminate:nil];
}

- (void)onMenuToggleVPN:(id)sender {
    goDarwinToggleVPN();
}

- (void)onMenuToggleKS:(id)sender {
    goDarwinToggleKS();
}

- (void)onMenuEmergencyReset:(id)sender {
    goDarwinEmergencyReset();
}

- (void)updateTrayWithVPN:(BOOL)vpnOn ks:(BOOL)ksOn subtitle:(NSString *)subtitle {
    if (@available(macOS 11.0, *)) {
        NSString *sym = @"shield.slash";
        if (vpnOn) {
            sym = @"shield.lefthalf.filled";
        } else if (ksOn) {
            sym = @"lock.shield.fill";
        }
        NSImage *img = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:@"SkrepaTunnel"];
        [img setTemplate:YES];
        self.statusItem.button.image = img;
    }
    self.statusItem.button.toolTip = [NSString stringWithFormat:@"SkrepaTunnel — %@", subtitle];
    self.statusHeaderItem.title = [NSString stringWithFormat:@"SkrepaTunnel · %@", subtitle];
    self.vpnToggleItem.title = vpnOn ? @"Выключить VPN" : @"Включить VPN";
    self.ksToggleItem.title = ksOn ? @"Выключить Kill Switch" : @"Включить Kill Switch";
}

// Open non-loopback links in default macOS browser
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    NSString *host = url.host.lowercaseString;
    if (host && ![host isEqualToString:@"127.0.0.1"] && ![host isEqualToString:@"localhost"]) {
        [[NSWorkspace sharedWorkspace] openURL:url];
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.request.URL) {
        [[NSWorkspace sharedWorkspace] openURL:navigationAction.request.URL];
    }
    return nil;
}

@end

void skrepa_darwin_run(const char *url) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        gDelegate = [[SkrepaAppDelegate alloc] init];
        gDelegate.initialURL = [NSString stringWithUTF8String:url];
        [NSApp setDelegate:gDelegate];
        [NSApp run];
    }
}

void skrepa_darwin_update_tray(int vpn_on, int ks_on, const char *subtitle) {
    NSString *sub = subtitle ? [NSString stringWithUTF8String:subtitle] : @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gDelegate) {
            [gDelegate updateTrayWithVPN:(vpn_on != 0) ks:(ks_on != 0) subtitle:sub];
        }
    });
}

void skrepa_darwin_notify_existing(void) {
    @autoreleasepool {
        [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kSkrepaShowNotification
                                                                       object:nil
                                                                     userInfo:nil
                                                           deliverImmediately:YES];
    }
}

void skrepa_darwin_quit_now(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gDelegate) {
            gDelegate.explicitQuit = YES;
        }
        [NSApp terminate:nil];
    });
}

char* skrepa_darwin_pick_app(void) {
    __block char *result = NULL;
    void (^block)(void) = ^{
        @autoreleasepool {
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.title = @"Выбери приложение";
            panel.canChooseFiles = YES;
            panel.canChooseDirectories = NO;
            panel.allowsMultipleSelection = NO;
            panel.directoryURL = [NSURL fileURLWithPath:@"/Applications"];
            if ([panel runModal] == NSModalResponseOK) {
                NSURL *url = panel.URL;
                if (url) {
                    NSString *name = nil;
                    NSBundle *bundle = [NSBundle bundleWithURL:url];
                    if (bundle) {
                        name = [bundle objectForInfoDictionaryKey:@"CFBundleExecutable"];
                    }
                    if (!name || name.length == 0) {
                        name = url.lastPathComponent;
                        if ([name.lowercaseString hasSuffix:@".app"]) {
                            name = [name substringToIndex:name.length - 4];
                        }
                    }
                    if (name && name.length > 0) {
                        result = strdup(name.UTF8String);
                    }
                }
            }
        }
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return result;
}
