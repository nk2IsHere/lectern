// mcsm_audio_out native decoders: whole-buffer MP3 (minimp3) and Ogg Vorbis
// (stb_vorbis, in mcsm_ogg.c) decode to interleaved float32. Public-domain decoders, pinned in
// third_party/ (spec ruling S5).
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define MINIMP3_IMPLEMENTATION
#define MINIMP3_FLOAT_OUTPUT
#include "minimp3_ex.h"

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

// Returns frames decoded, or -1; *out must be released with mcsm_audio_free.
MCSM_EXPORT int64_t mcsm_mp3_decode(const uint8_t *data, int64_t len, float **out,
                                    int32_t *channels, int32_t *rate) {
  mp3dec_t dec;
  mp3dec_file_info_t info;
  memset(&info, 0, sizeof info);
  if (mp3dec_load_buf(&dec, data, (size_t)len, &info, NULL, NULL) != 0 ||
      info.buffer == NULL || info.channels <= 0) {
    free(info.buffer);
    return -1;
  }
  *out = info.buffer;
  *channels = info.channels;
  *rate = info.hz;
  return (int64_t)(info.samples / (size_t)info.channels);
}

MCSM_EXPORT void mcsm_audio_free(void *p) { free(p); }
