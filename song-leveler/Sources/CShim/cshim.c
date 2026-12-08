#include "cshim.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>

struct cs_ring {
    float *buf; uint32_t cap;           // cap is a power of two (frames)
    _Atomic uint32_t r, w;
};

cs_ring *cs_ring_create(uint32_t frames) {
    uint32_t cap = 1; while (cap < frames) cap <<= 1;
    cs_ring *q = calloc(1, sizeof *q);
    q->buf = calloc((size_t)cap * 2, sizeof(float)); q->cap = cap;
    return q;
}
void cs_ring_destroy(cs_ring *q) { if (q) { free(q->buf); free(q); } }
uint32_t cs_ring_available(cs_ring *q) {
    return atomic_load_explicit(&q->w, memory_order_acquire) - atomic_load_explicit(&q->r, memory_order_acquire);
}
uint32_t cs_ring_write(cs_ring *q, const float *in, uint32_t n) {
    uint32_t w = atomic_load_explicit(&q->w, memory_order_relaxed);
    uint32_t r = atomic_load_explicit(&q->r, memory_order_acquire);
    uint32_t space = q->cap - (w - r); if (n > space) n = space;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t k = ((w + i) & (q->cap - 1)) * 2;
        q->buf[k] = in[2*i]; q->buf[k+1] = in[2*i+1];
    }
    atomic_store_explicit(&q->w, w + n, memory_order_release);
    return n;
}
uint32_t cs_ring_read(cs_ring *q, float *out, uint32_t n) {
    uint32_t r = atomic_load_explicit(&q->r, memory_order_relaxed);
    uint32_t w = atomic_load_explicit(&q->w, memory_order_acquire);
    uint32_t avail = w - r; if (n > avail) n = avail;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t k = ((r + i) & (q->cap - 1)) * 2;
        out[2*i] = q->buf[k]; out[2*i+1] = q->buf[k+1];
    }
    atomic_store_explicit(&q->r, r + n, memory_order_release);
    return n;
}
void cs_ring_clear(cs_ring *q) {   // consumer-side clear
    atomic_store_explicit(&q->r, atomic_load_explicit(&q->w, memory_order_acquire), memory_order_release);
}

cs_heartbeat *cs_heartbeat_open(const char *name, int create) {
    int fd = shm_open(name, create ? (O_CREAT | O_RDWR) : O_RDWR, 0666);
    if (fd < 0) return NULL;
    if (create && ftruncate(fd, sizeof(cs_heartbeat)) != 0) { close(fd); return NULL; }
    void *p = mmap(NULL, sizeof(cs_heartbeat), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (p == MAP_FAILED) return NULL;
    cs_heartbeat *h = p;
    if (create) { __atomic_store_n(&h->counter, 0, __ATOMIC_RELAXED); __atomic_store_n(&h->appError, 0, __ATOMIC_RELAXED); h->appPid = (uint64_t)getpid(); }
    return h;
}
void cs_heartbeat_beat(cs_heartbeat *h) { __atomic_fetch_add(&h->counter, 1, __ATOMIC_RELAXED); }
uint64_t cs_heartbeat_read(cs_heartbeat *h) { return __atomic_load_n(&h->counter, __ATOMIC_RELAXED); }
void cs_heartbeat_set_error(cs_heartbeat *h, uint64_t c) { __atomic_store_n(&h->appError, c, __ATOMIC_RELAXED); }
uint64_t cs_heartbeat_error(cs_heartbeat *h) { return __atomic_load_n(&h->appError, __ATOMIC_RELAXED); }

struct cs_flag { _Atomic int v; };
cs_flag *cs_flag_create(void) { return calloc(1, sizeof(cs_flag)); }
void cs_flag_store(cs_flag *f, int v) { atomic_store_explicit(&f->v, v, memory_order_release); }
int cs_flag_load(cs_flag *f) { return atomic_load_explicit(&f->v, memory_order_acquire); }
