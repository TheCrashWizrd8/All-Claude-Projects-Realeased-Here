#ifndef CSHIM_H
#define CSHIM_H
#include <stdint.h>

// ---- Lock-free single-producer/single-consumer stereo ring (interleaved float) ----
typedef struct cs_ring cs_ring;
cs_ring *cs_ring_create(uint32_t capacityFrames);
void     cs_ring_destroy(cs_ring *r);
uint32_t cs_ring_write(cs_ring *r, const float *interleavedLR, uint32_t frames);
uint32_t cs_ring_read(cs_ring *r, float *interleavedLR, uint32_t frames);
uint32_t cs_ring_available(cs_ring *r);
void     cs_ring_clear(cs_ring *r);

// ---- Heartbeat shared memory between the app and the watchdog process ----
typedef struct {
    uint64_t counter;      // incremented by the app's audio thread every render cycle
    uint64_t appError;     // non-zero: app reports an error (device lost, NaN, runaway level)
    uint64_t appPid;
} cs_heartbeat;

cs_heartbeat *cs_heartbeat_open(const char *name, int create);   // POSIX shm; NULL on failure
void     cs_heartbeat_beat(cs_heartbeat *h);
uint64_t cs_heartbeat_read(cs_heartbeat *h);
void     cs_heartbeat_set_error(cs_heartbeat *h, uint64_t code);
uint64_t cs_heartbeat_error(cs_heartbeat *h);

// ---- Tiny lock-free int flag for audio-thread <-> worker-thread signalling ----
typedef struct cs_flag cs_flag;
cs_flag *cs_flag_create(void);
void     cs_flag_store(cs_flag *f, int v);
int      cs_flag_load(cs_flag *f);
#endif
