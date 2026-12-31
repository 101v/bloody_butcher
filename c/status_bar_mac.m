#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum {
    BB_ACT_NONE = 0,
    BB_ACT_TOGGLE_WINDOW = 1,
    BB_ACT_TOGGLE_START_PAUSE = 2,
    BB_ACT_RESET = 3,
    BB_ACT_SKIP = 4,
    BB_ACT_TOGGLE_MUTE = 5,
    BB_ACT_QUICK_25 = 6,
    BB_ACT_QUICK_15 = 7,
    BB_ACT_QUICK_5 = 8,
    BB_ACT_QUICK_1 = 9,
    BB_ACT_EXIT = 10,
};

#define BB_QUEUE_CAP 64

static pthread_mutex_t g_sb_mu = PTHREAD_MUTEX_INITIALIZER;
static uint32_t g_sb_queue[BB_QUEUE_CAP];
static uint32_t g_sb_head = 0;
static uint32_t g_sb_tail = 0;
static int g_sb_pipe[2] = {-1, -1};

static NSStatusItem *g_status_item = nil;
static NSMenuItem *g_item_window = nil;
static NSMenuItem *g_item_toggle = nil;
static NSMenuItem *g_item_mute = nil;

@interface BBStatusTarget : NSObject
- (void)onMenuAction:(id)sender;
@end

static BBStatusTarget *g_target = nil;

static void bb_enqueue_action(uint32_t action) {
    pthread_mutex_lock(&g_sb_mu);
    uint32_t next = (g_sb_tail + 1u) % BB_QUEUE_CAP;
    if (next != g_sb_head) {
        g_sb_queue[g_sb_tail] = action;
        g_sb_tail = next;
    }
    int wfd = g_sb_pipe[1];
    pthread_mutex_unlock(&g_sb_mu);

    if (wfd >= 0) {
        uint8_t b = (uint8_t)(action & 0xFFu);
        ssize_t _ignored = write(wfd, &b, 1);
        (void)_ignored;
    }

    if (NSApp != nil) {
        NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                           location:NSZeroPoint
                                      modifierFlags:0
                                          timestamp:0
                                       windowNumber:0
                                            context:nil
                                            subtype:0
                                              data1:0
                                              data2:0];
        if (wake != nil) {
            [NSApp postEvent:wake atStart:NO];
        }
    }
}

@implementation BBStatusTarget
- (void)onMenuAction:(id)sender {
    if (![sender isKindOfClass:[NSMenuItem class]]) {
        return;
    }
    NSInteger tag = [(NSMenuItem *)sender tag];
    if (tag > 0) {
        bb_enqueue_action((uint32_t)tag);
    }
}
@end

static NSMenuItem *bb_make_item(NSString *title, NSInteger tag, NSString *key) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:@selector(onMenuAction:)
                                           keyEquivalent:key];
    item.target = g_target;
    item.tag = tag;
    return item;
}

static void bb_apply_title_on_main(NSString *title) {
    if (!g_status_item || !g_status_item.button) {
        return;
    }
    NSStatusBarButton *btn = g_status_item.button;
    btn.font = [NSFont monospacedDigitSystemFontOfSize:0.0 weight:NSFontWeightMedium];
    btn.title = title;
}

uint64_t bb_status_open(void) {
    if (g_status_item != nil) {
        return 1;
    }

    if (pipe(g_sb_pipe) != 0) {
        g_sb_pipe[0] = -1;
        g_sb_pipe[1] = -1;
        return 0;
    }
    for (int i = 0; i < 2; i++) {
        int fl = fcntl(g_sb_pipe[i], F_GETFL, 0);
        if (fl >= 0) {
            fcntl(g_sb_pipe[i], F_SETFL, fl | O_NONBLOCK);
        }
        fcntl(g_sb_pipe[i], F_SETFD, FD_CLOEXEC);
    }

    @autoreleasepool {
        [NSApplication sharedApplication];
        g_target = [[BBStatusTarget alloc] init];

        g_status_item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        if (!g_status_item) {
            close(g_sb_pipe[0]);
            close(g_sb_pipe[1]);
            g_sb_pipe[0] = -1;
            g_sb_pipe[1] = -1;
            return 0;
        }
        bb_apply_title_on_main(@"🍅");

        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Bloody Butcher"];
        menu.autoenablesItems = NO;

        g_item_window = bb_make_item(@"Open Bloody Butcher", BB_ACT_TOGGLE_WINDOW, @"");
        [menu addItem:g_item_window];
        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *hdr = [[NSMenuItem alloc] initWithTitle:@"Start Timer" action:nil keyEquivalent:@""];
        hdr.enabled = NO;
        [menu addItem:hdr];

        [menu addItem:bb_make_item(@"Focus · 25:00", BB_ACT_QUICK_25, @"")];
        [menu addItem:bb_make_item(@"Early · 15:00", BB_ACT_QUICK_15, @"")];
        [menu addItem:bb_make_item(@"Short Break · 05:00", BB_ACT_QUICK_5, @"")];
        [menu addItem:bb_make_item(@"Quick · 01:00", BB_ACT_QUICK_1, @"")];
        [menu addItem:[NSMenuItem separatorItem]];

        g_item_toggle = bb_make_item(@"Start", BB_ACT_TOGGLE_START_PAUSE, @"");
        [menu addItem:g_item_toggle];
        [menu addItem:bb_make_item(@"Reset", BB_ACT_RESET, @"")];
        [menu addItem:bb_make_item(@"Skip Phase", BB_ACT_SKIP, @"")];
        [menu addItem:[NSMenuItem separatorItem]];

        g_item_mute = bb_make_item(@"Mute Ticking", BB_ACT_TOGGLE_MUTE, @"");
        g_item_mute.state = NSControlStateValueOff;
        [menu addItem:g_item_mute];
        [menu addItem:[NSMenuItem separatorItem]];

        [menu addItem:bb_make_item(@"Exit Bloody Butcher", BB_ACT_EXIT, @"q")];

        g_status_item.menu = menu;
    }

    return 1;
}

int32_t bb_status_fd(void) {
    return (int32_t)g_sb_pipe[0];
}

void bb_status_set_title(const uint8_t *utf8, size_t len) {
    if (!g_status_item || !utf8 || len == 0) {
        return;
    }
    @autoreleasepool {
        NSString *s = [[NSString alloc] initWithBytes:utf8 length:len encoding:NSUTF8StringEncoding];
        if (s != nil) {
            bb_apply_title_on_main(s);
        }
    }
}

void bb_status_sync_menu(uint32_t window_visible, uint32_t running, uint32_t pristine, uint32_t muted) {
    if (!g_status_item) {
        return;
    }
    @autoreleasepool {
        if (g_item_window) {
            g_item_window.title = window_visible ? @"Hide Window" : @"Open Bloody Butcher";
        }
        if (g_item_toggle) {
            if (running) {
                g_item_toggle.title = @"Pause";
            } else if (pristine) {
                g_item_toggle.title = @"Start";
            } else {
                g_item_toggle.title = @"Resume";
            }
        }
        if (g_item_mute) {
            g_item_mute.state = muted ? NSControlStateValueOn : NSControlStateValueOff;
        }
    }
}

static void bb_sanitize_app_menu(void) {
    if (NSApp == nil || NSApp.mainMenu == nil || NSApp.mainMenu.numberOfItems == 0) {
        return;
    }
    NSMenuItem *first = [NSApp.mainMenu itemAtIndex:0];
    if (!first || !first.submenu) {
        return;
    }
    first.title = @"Bloody Butcher";
    first.submenu.title = @"Bloody Butcher";
    for (NSMenuItem *it in first.submenu.itemArray) {
        if (it.action == @selector(hide:)) {
            it.title = @"Hide Bloody Butcher";
        } else if ([it.title hasPrefix:@"Quit "]) {
            it.title = @"Quit Bloody Butcher";
        }
    }
}

void bb_status_set_window_mode(uint32_t visible) {
    if (NSApp == nil) {
        return;
    }
    @autoreleasepool {
        // Stay an accessory (menu-bar) app so macOS never replaces the top-left
        // menu bar with `blood run`'s hashed temporary executable name.
        if ([NSApp activationPolicy] != NSApplicationActivationPolicyAccessory) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        }
        bb_sanitize_app_menu();
        if (visible) {
            [NSApp activateIgnoringOtherApps:YES];
        }
    }
}

uint32_t bb_status_poll_action(void) {
    uint32_t out = BB_ACT_NONE;
    int drain_fd = -1;

    pthread_mutex_lock(&g_sb_mu);
    if (g_sb_head != g_sb_tail) {
        out = g_sb_queue[g_sb_head];
        g_sb_head = (g_sb_head + 1u) % BB_QUEUE_CAP;
    }
    if (g_sb_head == g_sb_tail) {
        drain_fd = g_sb_pipe[0];
    }
    pthread_mutex_unlock(&g_sb_mu);

    if (drain_fd >= 0) {
        uint8_t buf[64];
        while (read(drain_fd, buf, sizeof(buf)) > 0) {
            /* drain wakeup bytes */
        }
    }
    return out;
}

void bb_status_close(void) {
    @autoreleasepool {
        if (g_status_item != nil) {
            [[NSStatusBar systemStatusBar] removeStatusItem:g_status_item];
            g_status_item = nil;
        }
        g_item_window = nil;
        g_item_toggle = nil;
        g_item_mute = nil;
        g_target = nil;
    }

    pthread_mutex_lock(&g_sb_mu);
    g_sb_head = 0;
    g_sb_tail = 0;
    int rfd = g_sb_pipe[0];
    int wfd = g_sb_pipe[1];
    g_sb_pipe[0] = -1;
    g_sb_pipe[1] = -1;
    pthread_mutex_unlock(&g_sb_mu);

    if (rfd >= 0) close(rfd);
    if (wfd >= 0) close(wfd);
}
