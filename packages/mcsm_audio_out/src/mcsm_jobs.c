// mcsm_audio_out background decodes (research/2026-10-13/REPORT-audio-
// loading.md §4): a waveform FMOD keeps in memory is decoded whole on a
// worker thread, never on the render thread; the render polls the job and
// the instrument starts once its data is there (FMOD 1.06's late start).
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

int64_t mcsm_ogg_decode(const uint8_t *data, int64_t len, float **out, int32_t *channels,
                        int32_t *rate);
int64_t mcsm_mp3_decode(const uint8_t *data, int64_t len, float **out, int32_t *channels,
                        int32_t *rate);

typedef struct mcsm_job {
  char *path;
  int state;  // 0 queued, 1 done, −1 failed
  float *samples;
  int64_t frames;
  int32_t channels, rate;
  int released;  // the owner let go: the worker frees it when done
  struct mcsm_job *next;
} mcsm_job;

static pthread_mutex_t j_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t j_cond = PTHREAD_COND_INITIALIZER;
static mcsm_job *j_head = NULL, *j_tail = NULL;
static int j_worker = 0;

static void job_free(mcsm_job *j) {
  free(j->path);
  free(j->samples);
  free(j);
}

static void run(mcsm_job *j) {
  FILE *f = fopen(j->path, "rb");
  int ok = 0;
  if (f) {
    fseek(f, 0, SEEK_END);
    const long len = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *data = len > 0 ? (uint8_t *)malloc((size_t)len) : NULL;
    if (data && fread(data, 1, (size_t)len, f) == (size_t)len) {
      const size_t n = strlen(j->path);
      const int mp3 = n > 4 && (strcmp(j->path + n - 4, ".mp3") == 0 ||
                                strcmp(j->path + n - 4, ".MP3") == 0);
      float *out = NULL;
      int32_t ch = 0, rate = 0;
      const int64_t frames = mp3 ? mcsm_mp3_decode(data, len, &out, &ch, &rate)
                                 : mcsm_ogg_decode(data, len, &out, &ch, &rate);
      if (frames >= 0) {
        j->samples = out;
        j->frames = frames;
        j->channels = ch;
        j->rate = rate;
        ok = 1;
      }
    }
    free(data);
    fclose(f);
  }
  pthread_mutex_lock(&j_lock);
  j->state = ok ? 1 : -1;
  const int drop = j->released;
  pthread_mutex_unlock(&j_lock);
  if (drop) job_free(j);
}

static void *worker(void *arg) {
  (void)arg;
  for (;;) {
    pthread_mutex_lock(&j_lock);
    while (j_head == NULL) pthread_cond_wait(&j_cond, &j_lock);
    mcsm_job *j = j_head;
    j_head = j->next;
    if (j_head == NULL) j_tail = NULL;
    pthread_mutex_unlock(&j_lock);
    run(j);
  }
  return NULL;
}

// Queues a whole-file decode of [path] (.ogg, or .mp3 by extension).
MCSM_EXPORT mcsm_job *mcsm_decode_async(const char *path) {
  mcsm_job *j = (mcsm_job *)calloc(1, sizeof(mcsm_job));
  j->path = strdup(path);
  pthread_mutex_lock(&j_lock);
  if (j_tail) {
    j_tail->next = j;
  } else {
    j_head = j;
  }
  j_tail = j;
  if (!j_worker) {
    pthread_t t;
    if (pthread_create(&t, NULL, worker, NULL) == 0) {
      pthread_detach(t);
      j_worker = 1;
    }
  }
  pthread_cond_signal(&j_cond);
  pthread_mutex_unlock(&j_lock);
  return j;
}

// 0 queued or decoding, 1 done, −1 failed.
MCSM_EXPORT int32_t mcsm_job_state(mcsm_job *j) {
  pthread_mutex_lock(&j_lock);
  const int s = j->state;
  pthread_mutex_unlock(&j_lock);
  return s;
}

// A done job's samples (interleaved float32), frames, channels and rate.
MCSM_EXPORT float *mcsm_job_result(mcsm_job *j, int64_t *frames, int32_t *channels,
                                   int32_t *rate) {
  *frames = j->frames;
  *channels = j->channels;
  *rate = j->rate;
  return j->samples;
}

// Releases the job (and its samples); a running decode is freed when done.
MCSM_EXPORT void mcsm_job_release(mcsm_job *j) {
  pthread_mutex_lock(&j_lock);
  const int done = j->state != 0;
  j->released = 1;
  pthread_mutex_unlock(&j_lock);
  if (done) job_free(j);
}
