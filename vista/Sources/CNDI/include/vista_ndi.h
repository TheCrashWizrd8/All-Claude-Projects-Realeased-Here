// Minimal bridge to the NDI® SDK, loaded at runtime with dlopen so Vista starts even without it.
// NDI® is a registered trademark of Vizrt NDI AB. https://ndi.video/
#ifndef VISTA_NDI_H
#define VISTA_NDI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Tries each path in turn. Returns 1 when the NDI library is loaded and initialised, else 0 with a reason in `err`.
int vista_ndi_load(const char *const *paths, int count, char *err, int err_len);
/// The loaded library's version string, or "" if not loaded.
const char *vista_ndi_version(void);
/// Starts a sender with this source name. Returns NULL on failure.
void *vista_ndi_create_sender(const char *name);
/// Sends one progressive BGRX frame (8 bits per channel, top row first). Blocks until NDI has taken the pixels.
void vista_ndi_send(void *sender, const uint8_t *bgrx, int width, int height, int stride, int fps_n, int fps_d);
/// How many receivers (ProPresenter, NDI Studio Monitor, …) are connected right now.
int vista_ndi_connections(void *sender);
void vista_ndi_destroy_sender(void *sender);
/// Size of the frame struct this bridge was compiled with (72 on 64-bit), for checks.
int vista_ndi_frame_struct_size(void);
/// Check only: finds `source_name` with an NDI finder on this machine, connects a receiver and captures one frame.
/// Keeps sending `bgrx` meanwhile. Returns 2 = video received, 1 = source found but no video, 0 = not found, <0 = error.
int vista_ndi_loopback_test(void *sender, const char *source_name, const uint8_t *bgrx, int width, int height, int stride,
                            int timeout_ms, int *out_w, int *out_h, int *out_mean, char *found, int found_len);

#ifdef __cplusplus
}
#endif
#endif
