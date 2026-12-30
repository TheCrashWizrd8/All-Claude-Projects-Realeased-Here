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

// ---- Receiver side: used only by the render check to prove a local receiver (like ProPresenter) sees Vista. ----

typedef struct { const char *p_ndi_name; const char *p_url_address; } NDIlib_source_t;
typedef struct { bool show_local_sources; const char *p_groups; const char *p_extra_ips; } NDIlib_find_create_t;
typedef struct {
    NDIlib_source_t source_to_connect_to;
    int color_format;          // NDIlib_recv_color_format_BGRX_BGRA = 0
    int bandwidth;             // NDIlib_recv_bandwidth_highest = 100
    bool allow_video_fields;
    const char *p_ndi_recv_name;
} NDIlib_recv_create_v3_t;

typedef void *(*fn_find_create)(const NDIlib_find_create_t *);
typedef bool (*fn_find_wait)(void *, uint32_t);
typedef const NDIlib_source_t *(*fn_find_sources)(void *, uint32_t *);
typedef void (*fn_find_destroy)(void *);
typedef void *(*fn_recv_create)(const NDIlib_recv_create_v3_t *);
typedef int (*fn_recv_capture)(void *, NDIlib_video_frame_v2_t *, void *, void *, uint32_t);
typedef void (*fn_recv_free_video)(void *, const NDIlib_video_frame_v2_t *);
typedef void (*fn_recv_destroy)(void *);

int vista_ndi_loopback_test(void *sender, const char *source_name, const uint8_t *bgrx, int width, int height, int stride,
                            int timeout_ms, int *out_w, int *out_h, int *out_mean, char *found, int found_len) {
    if (!lib || !sender) return -1;
    fn_find_create f_create = (fn_find_create)dlsym(lib, "NDIlib_find_create_v2");
    fn_find_wait f_wait = (fn_find_wait)dlsym(lib, "NDIlib_find_wait_for_sources");
    fn_find_sources f_sources = (fn_find_sources)dlsym(lib, "NDIlib_find_get_current_sources");
    fn_find_destroy f_destroy = (fn_find_destroy)dlsym(lib, "NDIlib_find_destroy");
    fn_recv_create r_create = (fn_recv_create)dlsym(lib, "NDIlib_recv_create_v3");
    fn_recv_capture r_capture = (fn_recv_capture)dlsym(lib, "NDIlib_recv_capture_v2");
    fn_recv_free_video r_free = (fn_recv_free_video)dlsym(lib, "NDIlib_recv_free_video_v2");
    fn_recv_destroy r_destroy = (fn_recv_destroy)dlsym(lib, "NDIlib_recv_destroy");
    if (!f_create || !f_wait || !f_sources || !f_destroy || !r_create || !r_capture || !r_free || !r_destroy) return -2;

    NDIlib_find_create_t fc = { true, NULL, NULL };
    void *finder = f_create(&fc);
    if (!finder) return -3;
    NDIlib_source_t chosen = { NULL, NULL };
    char name_copy[256] = "", url_copy[256] = "";
    int waited = 0;
    while (waited < timeout_ms && !chosen.p_ndi_name) {
        vista_ndi_send(sender, bgrx, width, height, stride, 30000, 1000);
        f_wait(finder, 500); waited += 500;
        uint32_t n = 0;
        const NDIlib_source_t *list = f_sources(finder, &n);
        for (uint32_t i = 0; i < n; i++) {
            if (list[i].p_ndi_name && strstr(list[i].p_ndi_name, source_name)) {
                snprintf(name_copy, sizeof name_copy, "%s", list[i].p_ndi_name);
                if (list[i].p_url_address) snprintf(url_copy, sizeof url_copy, "%s", list[i].p_url_address);
                chosen.p_ndi_name = name_copy;
                chosen.p_url_address = url_copy[0] ? url_copy : NULL;
                break;
            }
        }
    }
    if (found && found_len > 0) snprintf(found, (size_t)found_len, "%s", name_copy);
    if (!chosen.p_ndi_name) { f_destroy(finder); return 0; }

    NDIlib_recv_create_v3_t rc = { chosen, 0, 100, false, "Vista check" };
    void *recv = r_create(&rc);
    f_destroy(finder);
    if (!recv) return -4;
    int result = 1;   // found but no video yet
    for (int t = 0; t < timeout_ms; t += 100) {
        vista_ndi_send(sender, bgrx, width, height, stride, 30000, 1000);
        NDIlib_video_frame_v2_t v; memset(&v, 0, sizeof v);
        if (r_capture(recv, &v, NULL, NULL, 100) == 1) {   // NDIlib_frame_type_video
            if (out_w) *out_w = v.xres;
            if (out_h) *out_h = v.yres;
            if (out_mean && v.p_data) {
                long long sum = 0, count = 0;
                for (int y = 0; y < v.yres; y += 37) for (int x = 0; x < v.xres; x += 41) {
                    const uint8_t *px = v.p_data + (size_t)y * (size_t)v.line_stride_in_bytes + (size_t)x * 4;
                    sum += px[0] + px[1] + px[2]; count += 3;
                }
                *out_mean = count ? (int)(sum / count) : 0;
            }
            r_free(recv, &v);
            result = 2;
            break;
        }
    }
    r_destroy(recv);
    return result;
}
