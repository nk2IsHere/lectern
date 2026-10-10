// mcsm_audio_out native decoders: whole-buffer MP3 (minimp3) and Ogg Vorbis
// (stb_vorbis) decode to interleaved float32. Public-domain decoders, pinned in
// third_party/ (spec ruling S5).
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_STDIO
#include "stb_vorbis.c"

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

MCSM_EXPORT int64_t mcsm_ogg_decode(const uint8_t *data, int64_t len, float **out,
                                    int32_t *channels, int32_t *rate) {
  int err = 0;
  stb_vorbis *v = stb_vorbis_open_memory(data, (int)len, &err, NULL);
  if (v == NULL) return -1;
  stb_vorbis_info i = stb_vorbis_get_info(v);
  unsigned int total = stb_vorbis_stream_length_in_samples(v);
  float *buf = (float *)malloc(sizeof(float) * ((size_t)total * (size_t)i.channels + 1));
  if (buf == NULL) {
    stb_vorbis_close(v);
    return -1;
  }
  int64_t got = 0;
  int n;
  while (got < (int64_t)total &&
         (n = stb_vorbis_get_samples_float_interleaved(
              v, i.channels, buf + got * i.channels,
              (int)(((int64_t)total - got) * i.channels))) > 0) {
    got += n;
  }
  stb_vorbis_close(v);
  *out = buf;
  *channels = i.channels;
  *rate = (int32_t)i.sample_rate;
  return got;
}

