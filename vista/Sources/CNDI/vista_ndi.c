// Runtime bridge to the NDI® SDK. NDI® is a registered trademark of Vizrt NDI AB. https://ndi.video/
// Only the handful of declarations Vista needs, matching the SDK's public C headers (Processing.NDI.Send.h,
// Processing.NDI.structs.h). The struct layout is checked below so a mismatch fails the build, not the video.
#include "vista_ndi.h"
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    const char *p_ndi_name;
    const char *p_groups;
    bool clock_video;
    bool clock_audio;
} NDIlib_send_create_t;

typedef struct {
    int xres, yres;
    uint32_t FourCC;
    int frame_rate_N, frame_rate_D;
    float picture_aspect_ratio;
    int frame_format_type;
    int64_t timecode;
    uint8_t *p_data;
    union { int line_stride_in_bytes; int data_size_in_bytes; };
    const char *p_metadata;
    int64_t timestamp;
} NDIlib_video_frame_v2_t;

_Static_assert(sizeof(NDIlib_video_frame_v2_t) == 72, "NDI video frame layout changed");
_Static_assert(offsetof(NDIlib_video_frame_v2_t, timecode) == 32, "NDI timecode offset");
_Static_assert(offsetof(NDIlib_video_frame_v2_t, p_data) == 40, "NDI data offset");

#define VISTA_FOURCC(a, b, c, d) ((uint32_t)(a) | ((uint32_t)(b) << 8) | ((uint32_t)(c) << 16) | ((uint32_t)(d) << 24))
#define FOURCC_BGRX VISTA_FOURCC('B', 'G', 'R', 'X')
#define FRAME_PROGRESSIVE 1
#define TIMECODE_SYNTHESIZE INT64_MAX

typedef bool (*fn_initialize)(void);
typedef const char *(*fn_version)(void);
typedef void *(*fn_send_create)(const NDIlib_send_create_t *);
typedef void (*fn_send_video)(void *, const NDIlib_video_frame_v2_t *);
typedef int (*fn_connections)(void *, uint32_t);
typedef void (*fn_send_destroy)(void *);

static void *lib;
static fn_initialize p_initialize;
static fn_version p_version;
static fn_send_create p_send_create;
static fn_send_video p_send_video;
static fn_connections p_connections;
static fn_send_destroy p_send_destroy;

int vista_ndi_frame_struct_size(void) { return (int)sizeof(NDIlib_video_frame_v2_t); }

int vista_ndi_load(const char *const *paths, int count, char *err, int err_len) {
    if (lib) return 1;
    char last[512] = "no paths given";
    for (int i = 0; i < count; i++) {
        void *h = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
        if (!h) { snprintf(last, sizeof last, "%s", dlerror()); continue; }
        p_initialize = (fn_initialize)dlsym(h, "NDIlib_initialize");
        p_version = (fn_version)dlsym(h, "NDIlib_version");
        p_send_create = (fn_send_create)dlsym(h, "NDIlib_send_create");
        p_send_video = (fn_send_video)dlsym(h, "NDIlib_send_send_video_v2");
        p_connections = (fn_connections)dlsym(h, "NDIlib_send_get_no_connections");
        p_send_destroy = (fn_send_destroy)dlsym(h, "NDIlib_send_destroy");
        if (!p_initialize || !p_send_create || !p_send_video || !p_send_destroy) {
            snprintf(last, sizeof last, "%s is not a usable NDI library", paths[i]);
            dlclose(h);
            continue;
        }
        if (!p_initialize()) {
            snprintf(last, sizeof last, "NDI refused to start (this Mac's processor may not be supported)");
            dlclose(h);
            continue;
        }
        lib = h;
        return 1;
    }
    if (err && err_len > 0) snprintf(err, (size_t)err_len, "%s", last);
    return 0;
}

const char *vista_ndi_version(void) { return (lib && p_version) ? p_version() : ""; }

void *vista_ndi_create_sender(const char *name) {
    if (!lib) return NULL;
    NDIlib_send_create_t c = { name, NULL, false, false };   // Vista paces its own frames
    return p_send_create(&c);
}

void vista_ndi_send(void *sender, const uint8_t *bgrx, int width, int height, int stride, int fps_n, int fps_d) {
    if (!lib || !sender || !bgrx) return;
    NDIlib_video_frame_v2_t f;
    memset(&f, 0, sizeof f);
    f.xres = width; f.yres = height;
    f.FourCC = FOURCC_BGRX;
    f.frame_rate_N = fps_n; f.frame_rate_D = fps_d;
    f.picture_aspect_ratio = (float)width / (float)height;
    f.frame_format_type = FRAME_PROGRESSIVE;
    f.timecode = TIMECODE_SYNTHESIZE;
    f.p_data = (uint8_t *)bgrx;
    f.line_stride_in_bytes = stride;
    f.p_metadata = NULL;
    f.timestamp = 0;
    p_send_video(sender, &f);
}

int vista_ndi_connections(void *sender) {
    if (!lib || !sender || !p_connections) return 0;
    return p_connections(sender, 0);
}

void vista_ndi_destroy_sender(void *sender) {
    if (lib && sender) p_send_destroy(sender);
}
