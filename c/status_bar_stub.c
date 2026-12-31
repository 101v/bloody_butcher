#include <stddef.h>
#include <stdint.h>

uint64_t bb_status_open(void) {
    return 0;
}

int32_t bb_status_fd(void) {
    return -1;
}

void bb_status_set_title(const uint8_t *utf8, size_t len) {
    (void)utf8;
    (void)len;
}

void bb_status_sync_menu(uint32_t window_visible, uint32_t running, uint32_t pristine, uint32_t muted) {
    (void)window_visible;
    (void)running;
    (void)pristine;
    (void)muted;
}

void bb_status_set_window_mode(uint32_t visible) {
    (void)visible;
}

uint32_t bb_status_poll_action(void) {
    return 0;
}

void bb_status_close(void) {}
