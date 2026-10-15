// mcsm_audio_out decoded-audio cache (docs/superpowers/specs/2026-10-15-
// audio-preload-design.md): whole-file decodes (in-memory bank waveforms,
// voice lines) to interleaved float32, keyed by path, process-wide. Any
// isolate may ask for a file ahead of need (mcsm_pcm_want: the sim's
// preloader) or take it to play (mcsm_pcm_acquire: the render isolate); the
// samples live in native memory, so neither the decode nor the data touch
// the Dart heap the isolates share. Decodes run on low-priority native
// threads. Entries nobody holds are dropped two scene changes after they
// were last wanted, or oldest first while the cache is over its budget.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#if defined(__APPLE__)
#include <pthread/qos.h>
#endif

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

int64_t mcsm_ogg_decode(const uint8_t *data, int64_t len, float **out, int32_t *channels,
                        int32_t *rate);
int64_t mcsm_mp3_decode(const uint8_t *data, int64_t len, float **out, int32_t *channels,
                        int32_t *rate);

enum { QUEUED = 0, READY = 1, DECODING = 2, FAILED = -1 };

typedef struct pcm_entry {
  char *path;
  uint64_t hash;
  int state;
  float *samples;
  int64_t frames;
  int32_t channels, rate;
  int refs;     // holders (Dart sources); never dropped while > 0
  int64_t gen;  // the newest scene generation that wanted or took it
  int64_t used; // LRU stamp
  int queued;   // in the decode queue
  struct pcm_entry *hnext;        // hash chain
  struct pcm_entry *qprev, *qnext; // decode queue
  struct pcm_entry *anext;        // all entries
} pcm_entry;

#define BUCKETS 4096
static pthread_mutex_t c_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t c_work = PTHREAD_COND_INITIALIZER;  // queue not empty
static pthread_cond_t c_done = PTHREAD_COND_INITIALIZER;  // a decode finished
static pcm_entry *c_table[BUCKETS];
static pcm_entry *c_all = NULL;
static pcm_entry *q_head = NULL, *q_tail = NULL;
static int c_workers = 0;
static int64_t c_gen = 0, c_clock = 0;
static int64_t c_budget = (int64_t)512 << 20;
// Statistics (mcsm_pcm_stats).
static int64_t s_bytes = 0, s_entries = 0, s_decoded = 0, s_decode_us = 0, s_evicted = 0,
               s_hits = 0, s_misses = 0, s_waits = 0, s_wait_us = 0, s_wanted = 0,
               s_failed = 0;

static uint64_t fnv(const char *s) {
  uint64_t h = 1469598103934665603ull;
  for (; *s; s++) h = (h ^ (uint8_t)*s) * 1099511628211ull;
  return h;
}

static int64_t now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000 + ts.tv_nsec / 1000;
}

static int64_t bytes_of(const pcm_entry *e) {
  return e->state == READY ? e->frames * e->channels * (int64_t)sizeof(float) : 0;
}

static void q_unlink(pcm_entry *e) {
  if (!e->queued) return;
  if (e->qprev) e->qprev->qnext = e->qnext; else q_head = e->qnext;
  if (e->qnext) e->qnext->qprev = e->qprev; else q_tail = e->qprev;
  e->qprev = e->qnext = NULL;
  e->queued = 0;
}

static void q_push(pcm_entry *e, int front) {
  if (e->queued) {
    if (!front || q_head == e) return;
    q_unlink(e);
  }
  e->queued = 1;
  if (front) {
    e->qnext = q_head;
    if (q_head) q_head->qprev = e; else q_tail = e;
    q_head = e;
  } else {
    e->qprev = q_tail;
    if (q_tail) q_tail->qnext = e; else q_head = e;
    q_tail = e;
  }
}

static pcm_entry *find(const char *path, uint64_t h) {
  for (pcm_entry *e = c_table[h % BUCKETS]; e; e = e->hnext) {
    if (e->hash == h && strcmp(e->path, path) == 0) return e;
  }
  return NULL;
}

// Unlinks and frees [e] (refs == 0, not decoding). Under the lock.
static void drop(pcm_entry *e) {
  q_unlink(e);
  pcm_entry **l = &c_table[e->hash % BUCKETS];
  while (*l != e) l = &(*l)->hnext;
  *l = e->hnext;
  l = &c_all;
  while (*l != e) l = &(*l)->anext;
  *l = e->anext;
  s_bytes -= bytes_of(e);
  s_entries--;
  s_evicted++;
  free(e->samples);
  free(e->path);
  free(e);
}

static int droppable(const pcm_entry *e) { return e->refs == 0 && e->state != DECODING; }

// While over budget, drops the least recently used entry nobody holds.
static void trim_budget(void) {
  while (s_bytes > c_budget) {
    pcm_entry *victim = NULL;
    for (pcm_entry *e = c_all; e; e = e->anext) {
      if (!droppable(e) || e->state != READY) continue;
      if (!victim || e->used < victim->used) victim = e;
    }
    if (!victim) return;
    drop(victim);
  }
}

static void decode(pcm_entry *e) {
  const int64_t t0 = now_us();
  FILE *f = fopen(e->path, "rb");
  int ok = 0;
  float *out = NULL;
  int64_t frames = 0;
  int32_t ch = 0, rate = 0;
  if (f) {
    fseek(f, 0, SEEK_END);
    const long len = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *data = len > 0 ? (uint8_t *)malloc((size_t)len) : NULL;
    if (data && fread(data, 1, (size_t)len, f) == (size_t)len) {
      const size_t n = strlen(e->path);
      const int mp3 = n > 4 && (strcmp(e->path + n - 4, ".mp3") == 0 ||
                                strcmp(e->path + n - 4, ".MP3") == 0);
      frames = mp3 ? mcsm_mp3_decode(data, len, &out, &ch, &rate)
                   : mcsm_ogg_decode(data, len, &out, &ch, &rate);
      ok = frames >= 0;
    }
    free(data);
    fclose(f);
  }
  pthread_mutex_lock(&c_lock);
  if (ok) {
    e->samples = out;
    e->frames = frames;
    e->channels = ch;
    e->rate = rate;
    e->state = READY;
    s_bytes += bytes_of(e);
  } else {
    free(out);
    e->state = FAILED;
    s_failed++;
  }
  s_decoded++;
  s_decode_us += now_us() - t0;
  trim_budget();
  pthread_cond_broadcast(&c_done);
  pthread_mutex_unlock(&c_lock);
}

static void *worker(void *arg) {
  (void)arg;
#if defined(__APPLE__)
  // Below the UI, raster and audio threads: preloading never competes with
  // a frame.
  pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0);
#endif
  for (;;) {
    pthread_mutex_lock(&c_lock);
    while (q_head == NULL) pthread_cond_wait(&c_work, &c_lock);
    pcm_entry *e = q_head;
    q_unlink(e);
    e->state = DECODING;
    pthread_mutex_unlock(&c_lock);
    decode(e);
  }
  return NULL;
}

#define WORKERS 2

// Under the lock: [path]'s entry, made (and queued) when new.
static pcm_entry *get(const char *path, int front) {
  const uint64_t h = fnv(path);
  pcm_entry *e = find(path, h);
  if (e == NULL) {
    e = (pcm_entry *)calloc(1, sizeof(pcm_entry));
    e->path = strdup(path);
    e->hash = h;
    e->state = QUEUED;
    e->hnext = c_table[h % BUCKETS];
    c_table[h % BUCKETS] = e;
    e->anext = c_all;
    c_all = e;
    s_entries++;
    q_push(e, front);
    while (c_workers < WORKERS) {
      pthread_t t;
      if (pthread_create(&t, NULL, worker, NULL) != 0) break;
      pthread_detach(t);
      c_workers++;
    }
    pthread_cond_signal(&c_work);
  } else if (front && e->state == QUEUED) {
    q_push(e, 1);
  }
  e->gen = c_gen;
  e->used = ++c_clock;
  return e;
}

// Asks for [path] ahead of need (queued behind earlier asks; an entry that
// is there is kept for this scene). Returns its state: 0 queued, 1 ready,
// 2 decoding, −1 failed.
MCSM_EXPORT int32_t mcsm_pcm_want(const char *path) {
  pthread_mutex_lock(&c_lock);
  s_wanted++;
  const int s = get(path, 0)->state;
  pthread_mutex_unlock(&c_lock);
  return s;
}

// Takes [path] to play: a reference (mcsm_pcm_release gives it back); a file
// not decoded yet moves to the front of the queue.
MCSM_EXPORT pcm_entry *mcsm_pcm_acquire(const char *path) {
  pthread_mutex_lock(&c_lock);
  pcm_entry *e = get(path, 1);
  e->refs++;
  if (e->state == READY) s_hits++; else s_misses++;
  pthread_mutex_unlock(&c_lock);
  return e;
}

MCSM_EXPORT int32_t mcsm_pcm_state(pcm_entry *e) {
  pthread_mutex_lock(&c_lock);
  const int s = e->state;
  pthread_mutex_unlock(&c_lock);
  return s;
}

// Waits until [e] is decoded, decoding it on the calling thread when no
// worker has started it. Returns its state (1 or −1).
MCSM_EXPORT int32_t mcsm_pcm_wait(pcm_entry *e) {
  const int64_t t0 = now_us();
  pthread_mutex_lock(&c_lock);
  if (e->state == READY || e->state == FAILED) {
    pthread_mutex_unlock(&c_lock);
    return e->state;
  }
  s_waits++;
  if (e->state == QUEUED) {
    q_unlink(e);
    e->state = DECODING;
    pthread_mutex_unlock(&c_lock);
    decode(e);
    pthread_mutex_lock(&c_lock);
  }
  while (e->state == DECODING) pthread_cond_wait(&c_done, &c_lock);
  const int s = e->state;
  s_wait_us += now_us() - t0;
  pthread_mutex_unlock(&c_lock);
  return s;
}

// A ready entry's samples (interleaved float32; valid while referenced).
MCSM_EXPORT float *mcsm_pcm_data(pcm_entry *e, int64_t *frames, int32_t *channels,
                                 int32_t *rate) {
  pthread_mutex_lock(&c_lock);
  *frames = e->frames;
  *channels = e->channels;
  *rate = e->rate;
  float *p = e->samples;
  pthread_mutex_unlock(&c_lock);
  return p;
}

// Gives a reference back (a Dart source's finalizer). The entry stays cached
// until a scene change or the budget drops it.
MCSM_EXPORT void mcsm_pcm_release(void *p) {
  pcm_entry *e = (pcm_entry *)p;
  pthread_mutex_lock(&c_lock);
  if (e->refs > 0) e->refs--;
  trim_budget();
  pthread_mutex_unlock(&c_lock);
}

// A scene change: entries nobody holds and nobody wanted since the change
// before this one are dropped (queued ones leave the queue), so the scene
// being left and the next scene's preloads stay until the change after.
MCSM_EXPORT void mcsm_pcm_scene_changed(void) {
  pthread_mutex_lock(&c_lock);
  c_gen++;
  for (pcm_entry *e = c_all, *next; e; e = next) {
    next = e->anext;
    if (droppable(e) && e->gen < c_gen - 1) drop(e);
  }
  pthread_mutex_unlock(&c_lock);
}

// Decoded bytes kept before the oldest unheld entries are dropped.
MCSM_EXPORT void mcsm_pcm_set_budget(int64_t bytes) {
  pthread_mutex_lock(&c_lock);
  c_budget = bytes;
  trim_budget();
  pthread_mutex_unlock(&c_lock);
}

// Drops every entry nobody holds (tests, shutdown).
MCSM_EXPORT void mcsm_pcm_clear(void) {
  pthread_mutex_lock(&c_lock);
  for (pcm_entry *e = c_all, *next; e; e = next) {
    next = e->anext;
    if (droppable(e)) drop(e);
  }
  pthread_mutex_unlock(&c_lock);
}

// [out] (12 int64s): entries, decoded bytes, queued, decodes done, decode µs,
// dropped, acquires ready, acquires not ready, waits, wait µs, wants, failed.
MCSM_EXPORT void mcsm_pcm_stats(int64_t *out) {
  pthread_mutex_lock(&c_lock);
  int64_t queued = 0;
  for (pcm_entry *e = q_head; e; e = e->qnext) queued++;
  const int64_t v[12] = {s_entries, s_bytes,   queued, s_decoded, s_decode_us, s_evicted,
                         s_hits,    s_misses,  s_waits, s_wait_us, s_wanted,   s_failed};
  memcpy(out, v, sizeof v);
  pthread_mutex_unlock(&c_lock);
}
