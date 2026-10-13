// mcsm_audio_out streamed Ogg Vorbis (research/2026-10-13/REPORT-audio-
// loading.md §4): a waveform FMOD streams (WAIB loading mode 2) is decoded
// incrementally, never whole on the render thread. Each stream memory-maps
// its file, decodes a head synchronously at open (the start and loops back
// to it play at once), and a single feeder thread keeps a ring of decoded
// frames ahead of the reader. The render thread only copies from the head or
// the ring; frames not decoded yet read as silence and are counted.
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define STB_VORBIS_HEADER_ONLY
#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_STDIO
#include "stb_vorbis.c"

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

typedef struct mcsm_stream {
  pthread_mutex_t lock;
  int32_t channels, rate;
  int64_t total;  // frames in the file
  float *head;
  int64_t head_frames;
  float *ring;  // circular: frame f at (f % cap)
  int64_t cap, base, filled;
  int64_t consumed;  // the end of the latest read
  int64_t seek_req;  // −1: none
  int64_t missing;   // frames read as silence (not decoded yet)
  int closed;
  int state;  // 0 opening (on the feeder), 1 open, −1 failed
  char *path;
  double head_seconds;
  // Feeder-owned.
  stb_vorbis *v;
  int64_t dec_pos;
  void *map;
  size_t map_len;
  struct mcsm_stream *next;
} mcsm_stream;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static mcsm_stream *g_streams = NULL;
static int g_feeder = 0;

static void ring_put(mcsm_stream *s, const float *src, int64_t n) {
  const int ch = s->channels;
  for (int64_t i = 0; i < n; i++) {
    const int64_t at = ((s->base + s->filled + i) % s->cap) * ch;
    memcpy(s->ring + at, src + i * ch, sizeof(float) * ch);
  }
  s->filled += n;
}

static int stream_init(mcsm_stream *s);

static void stream_free(mcsm_stream *s) {
  free(s->path);
  if (s->v) stb_vorbis_close(s->v);
  if (s->map) munmap(s->map, s->map_len);
  free(s->head);
  free(s->ring);
  pthread_mutex_destroy(&s->lock);
  free(s);
}

// One feeder pass over a stream: a pending seek, then decode while the ring
// has room. Returns 1 if it decoded anything.
static int feed(mcsm_stream *s, float *tmp, int64_t tmp_frames) {
  int worked = 0;
  if (s->state == 0) {
    const int ok = stream_init(s);
    pthread_mutex_lock(&s->lock);
    s->state = ok ? 1 : -1;
    pthread_mutex_unlock(&s->lock);
    return 1;
  }
  if (s->state < 0) return 0;
  pthread_mutex_lock(&s->lock);
  int64_t seek = s->seek_req;
  s->seek_req = -1;
  pthread_mutex_unlock(&s->lock);
  if (seek >= 0) {
    if (seek > s->total) seek = s->total;
    stb_vorbis_seek(s->v, (unsigned int)seek);
    s->dec_pos = seek;
    pthread_mutex_lock(&s->lock);
    s->base = seek;
    s->filled = 0;
    pthread_mutex_unlock(&s->lock);
    worked = 1;
  }
  for (;;) {
    pthread_mutex_lock(&s->lock);
    if (s->seek_req >= 0) {
      pthread_mutex_unlock(&s->lock);
      return 1;
    }
    // Keep an eighth of the ring behind the reader (re-reads of recent
    // frames, the interpolation's next frame).
    const int64_t keep = s->consumed - s->cap / 8;
    if (keep > s->base) {
      const int64_t drop = keep - s->base < s->filled ? keep - s->base : s->filled;
      s->base += drop;
      s->filled -= drop;
    }
    int64_t room = s->cap - s->filled;
    const int64_t next = s->base + s->filled;
    pthread_mutex_unlock(&s->lock);
    if (room <= 0 || s->dec_pos >= s->total || next != s->dec_pos) break;
    if (room > tmp_frames) room = tmp_frames;
    const int n = stb_vorbis_get_samples_float_interleaved(
        s->v, s->channels, tmp, (int)(room * s->channels));
    if (n <= 0) {
      s->dec_pos = s->total;
      break;
    }
    pthread_mutex_lock(&s->lock);
    if (s->seek_req < 0 && s->base + s->filled == s->dec_pos) ring_put(s, tmp, n);
    pthread_mutex_unlock(&s->lock);
    s->dec_pos += n;
    worked = 1;
  }
  return worked;
}

static void *feeder(void *arg) {
  (void)arg;
  const int64_t tmp_frames = 4096;
  float *tmp = (float *)malloc(sizeof(float) * tmp_frames * 8);
  for (;;) {
    int worked = 0;
    pthread_mutex_lock(&g_lock);
    mcsm_stream **link = &g_streams;
    while (*link) {
      mcsm_stream *s = *link;
      if (s->closed) {
        *link = s->next;
        stream_free(s);
        continue;
      }
      link = &s->next;
    }
    mcsm_stream *list = g_streams;
    pthread_mutex_unlock(&g_lock);
    // Streams are only unlinked by this thread, so the list stays valid.
    for (mcsm_stream *s = list; s; s = s->next) worked |= feed(s, tmp, tmp_frames);
    if (!worked) {
      struct timespec ts = {0, 5 * 1000 * 1000};
      nanosleep(&ts, NULL);
    }
  }
  return NULL;
}

// Maps and opens the file and decodes the head (on the feeder thread).
static int stream_init(mcsm_stream *s) {
  const int fd = open(s->path, O_RDONLY);
  if (fd < 0) return 0;
  struct stat st;
  if (fstat(fd, &st) != 0 || st.st_size <= 0) {
    close(fd);
    return 0;
  }
  void *map = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
  close(fd);
  if (map == MAP_FAILED) return 0;
  int err = 0;
  stb_vorbis *v = stb_vorbis_open_memory((const unsigned char *)map, (int)st.st_size, &err, NULL);
  if (v == NULL) {
    munmap(map, (size_t)st.st_size);
    return 0;
  }
  const stb_vorbis_info info = stb_vorbis_get_info(v);
  const int ch = info.channels;
  const int32_t rate = (int32_t)info.sample_rate;
  const int64_t total = stb_vorbis_stream_length_in_samples(v);
  int64_t want = (int64_t)(s->head_seconds * rate);
  if (want > total) want = total;
  float *head = (float *)malloc(sizeof(float) * (size_t)(want + 1) * (size_t)ch);
  int64_t got = 0;
  int n;
  while (got < want &&
         (n = stb_vorbis_get_samples_float_interleaved(v, ch, head + got * ch,
                                                       (int)((want - got) * ch))) > 0) {
    got += n;
  }
  const int64_t cap = (int64_t)rate * 2;
  float *ring = (float *)malloc(sizeof(float) * (size_t)cap * (size_t)ch);
  pthread_mutex_lock(&s->lock);
  s->v = v;
  s->map = map;
  s->map_len = (size_t)st.st_size;
  s->channels = ch;
  s->rate = rate;
  s->total = total;
  s->head = head;
  s->head_frames = got;
  s->dec_pos = got;
  s->cap = cap;
  s->ring = ring;
  s->base = got;
  s->consumed = got;
  pthread_mutex_unlock(&s->lock);
  return 1;
}

// Queues [path] (Ogg Vorbis) for the feeder, which opens it and decodes a
// [head_seconds] head; until then reads are silence and
// mcsm_stream_ready is 0.
MCSM_EXPORT mcsm_stream *mcsm_stream_open(const char *path, double head_seconds) {
  mcsm_stream *s = (mcsm_stream *)calloc(1, sizeof(mcsm_stream));
  pthread_mutex_init(&s->lock, NULL);
  s->path = strdup(path);
  s->head_seconds = head_seconds;
  s->seek_req = -1;
  s->state = 0;
  pthread_mutex_lock(&g_lock);
  s->next = g_streams;
  g_streams = s;
  if (!g_feeder) {
    pthread_t t;
    if (pthread_create(&t, NULL, feeder, NULL) == 0) {
      pthread_detach(t);
      g_feeder = 1;
    }
  }
  pthread_mutex_unlock(&g_lock);
  return s;
}

// 1 open, 0 still opening, −1 failed.
MCSM_EXPORT int32_t mcsm_stream_ready(mcsm_stream *s) {
  pthread_mutex_lock(&s->lock);
  const int r = s->state;
  pthread_mutex_unlock(&s->lock);
  return r;
}

MCSM_EXPORT void mcsm_stream_info(mcsm_stream *s, int32_t *channels, int32_t *rate,
                                  int64_t *frames) {
  *channels = s->channels;
  *rate = s->rate;
  *frames = s->total;
}

// Copies [count] frames from [frame] into [out] (interleaved): the head, the
// ring, or silence where neither has them yet. Asks the feeder to move when
// the ring isn't where the reader needs it. Returns the frames that had data.
MCSM_EXPORT int64_t mcsm_stream_read(mcsm_stream *s, float *out, int64_t frame, int64_t count) {
  pthread_mutex_lock(&s->lock);
  if (s->state != 1) {
    pthread_mutex_unlock(&s->lock);
    return 0;
  }
  const int ch = s->channels;
  int64_t served = 0;
  for (int64_t i = 0; i < count; i++) {
    const int64_t f = frame + i;
    float *dst = out + i * ch;
    if (f >= 0 && f < s->head_frames) {
      memcpy(dst, s->head + f * ch, sizeof(float) * ch);
      served++;
    } else if (f >= s->base && f < s->base + s->filled) {
      memcpy(dst, s->ring + (f % s->cap) * ch, sizeof(float) * ch);
      served++;
    } else {
      memset(dst, 0, sizeof(float) * ch);
    }
  }
  const int64_t end = frame + count;
  // The first frame the ring must hold next: past the head.
  const int64_t need = end > s->head_frames ? (frame > s->head_frames ? frame : s->head_frames)
                                            : s->head_frames;
  if (need < s->total) {
    const int64_t slack = 4096;
    if (need < s->base || need > s->base + s->filled + slack) {
      s->seek_req = need;
      s->consumed = need;
    } else if (end > s->consumed || end < s->consumed - s->cap / 2) {
      s->consumed = end;
    }
  }
  int64_t lost = 0;
  for (int64_t f = frame; f < end; f++) {
    if (f >= s->head_frames && f < s->total && !(f >= s->base && f < s->base + s->filled)) lost++;
  }
  s->missing += lost;
  pthread_mutex_unlock(&s->lock);
  return served;
}

// Frames read as silence so far (cleared by the call).
MCSM_EXPORT int64_t mcsm_stream_take_missing(mcsm_stream *s) {
  pthread_mutex_lock(&s->lock);
  const int64_t m = s->missing;
  s->missing = 0;
  pthread_mutex_unlock(&s->lock);
  return m;
}

// The feeder frees it.
MCSM_EXPORT void mcsm_stream_close(mcsm_stream *s) {
  pthread_mutex_lock(&s->lock);
  s->closed = 1;
  pthread_mutex_unlock(&s->lock);
}
