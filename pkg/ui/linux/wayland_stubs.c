// The optional WaylandHost extension remains callable on other desktop hosts
// and on Linux builds without the desktop development headers.
#include <stdint.h>
#ifdef __linux__
#include "ui_linux.h"
#endif

#if !defined(UI_LINUX_HAS_SHELL) || !UI_LINUX_HAS_SHELL
void blood_linux_stage_layer(const void *request, uint64_t count) {
    (void)request; (void)count;
}
uint64_t blood_linux_layer_active(uint64_t handle) {
    (void)handle;
    return 0;
}
uint64_t blood_ui_set_pointer_lock(uint64_t on) {
    (void)on;
    return 0;
}
uint64_t blood_ui_take_pointer_motion(float *out, uint64_t n) {
    if (out && n >= 2) { out[0] = 0.0f; out[1] = 0.0f; }
    return 0;
}
#endif
