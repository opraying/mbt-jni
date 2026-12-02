#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "moonbit.h"

#define JNI_AAUDIO_STATE_OPEN 0
#define JNI_AAUDIO_STATE_RUNNING 1
#define JNI_AAUDIO_STATE_PAUSED 2
#define JNI_AAUDIO_STATE_CLOSED 3
#define JNI_AAUDIO_STATE_DISCONNECTED 4

#define JNI_AAUDIO_MIN_RING_FRAMES 256
#define JNI_AAUDIO_MAX_RING_FRAMES (1 << 24)

/*
 * Lock-free SPSC ring buffer for interleaved float32 PCM frames.
 * Uses 32-bit atomic frame cursors (capacity <= 2^24) so ARMv7-A / ILP32
 * never emits __atomic_*_8 helper dependencies.
 */
typedef struct {
  float *buf;
  uint32_t capacity_frames;
  uint32_t mask;
  int32_t channels;
  _Atomic uint32_t write_frame;
  _Atomic uint32_t read_frame;
  _Atomic uint32_t underrun_callbacks;
  _Atomic uint32_t rendered_seq;
  uint64_t rendered_frames;
} jni_audio_ring_t;

static uint32_t round_up_pow2_frames(int32_t req) {
  uint32_t cap = JNI_AAUDIO_MIN_RING_FRAMES;
  uint32_t target = req > JNI_AAUDIO_MIN_RING_FRAMES
                        ? (uint32_t)req
                        : (uint32_t)JNI_AAUDIO_MIN_RING_FRAMES;
  if (target > (uint32_t)JNI_AAUDIO_MAX_RING_FRAMES) {
    target = (uint32_t)JNI_AAUDIO_MAX_RING_FRAMES;
  }
  while (cap < target && cap < (uint32_t)JNI_AAUDIO_MAX_RING_FRAMES) {
    cap <<= 1U;
  }
  return cap;
}

static int ring_init(jni_audio_ring_t *r, int32_t capacity_frames,
                     int32_t channels) {
  uint32_t cap;
  size_t total_floats;
  if (r == NULL || channels <= 0 || channels > 32) {
    return -1;
  }
  cap = round_up_pow2_frames(capacity_frames);
  total_floats = (size_t)cap * (size_t)channels;
  r->buf = (float *)calloc(total_floats, sizeof(float));
  if (r->buf == NULL) {
    return -1;
  }
  r->capacity_frames = cap;
  r->mask = cap - 1U;
  r->channels = channels;
  atomic_init(&r->write_frame, 0U);
  atomic_init(&r->read_frame, 0U);
  atomic_init(&r->underrun_callbacks, 0U);
  atomic_init(&r->rendered_seq, 0U);
  r->rendered_frames = 0ULL;
  return 0;
}

static void ring_destroy(jni_audio_ring_t *r) {
  if (r != NULL && r->buf != NULL) {
    free(r->buf);
    r->buf = NULL;
  }
}

static uint32_t ring_buffered(const jni_audio_ring_t *r) {
  uint32_t w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  uint32_t rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  return (uint32_t)(w - rd);
}

static uint32_t ring_available_write(const jni_audio_ring_t *r) {
  uint32_t used = ring_buffered(r);
  return used <= r->capacity_frames ? (r->capacity_frames - used) : 0U;
}

static void ring_reset(jni_audio_ring_t *r) {
  uint32_t rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  atomic_store_explicit(&r->write_frame, rd, memory_order_release);
}

static uint64_t ring_load_rendered(const jni_audio_ring_t *r) {
  uint32_t s1;
  uint32_t s2;
  uint64_t val;
  for (;;) {
    s1 = atomic_load_explicit(&r->rendered_seq, memory_order_acquire);
    if ((s1 & 1U) != 0U) {
      continue;
    }
    val = r->rendered_frames;
    atomic_thread_fence(memory_order_acquire);
    s2 = atomic_load_explicit(&r->rendered_seq, memory_order_acquire);
    if (s1 == s2) {
      return val;
    }
  }
}

static int32_t ring_write_raw(jni_audio_ring_t *r, const void *src_bytes,
                              int32_t frame_count) {
  uint32_t w;
  uint32_t rd;
  uint32_t avail;
  uint32_t to_write;
  uint32_t idx;
  uint32_t first;
  uint32_t second;
  size_t ch;
  const uint8_t *in = (const uint8_t *)src_bytes;
  if (r == NULL || r->buf == NULL || src_bytes == NULL || frame_count < 0) {
    return -1;
  }
  if (frame_count == 0) {
    return 0;
  }
  w = atomic_load_explicit(&r->write_frame, memory_order_relaxed);
  rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  avail = r->capacity_frames - (uint32_t)(w - rd);
  if (avail == 0U) {
    return 0;
  }
  to_write = (uint32_t)frame_count < avail ? (uint32_t)frame_count : avail;
  ch = (size_t)r->channels;
  idx = w & r->mask;
  first = r->capacity_frames - idx;
  if (first > to_write) {
    first = to_write;
  }
  second = to_write - first;
  memcpy(r->buf + (size_t)idx * ch, in, (size_t)first * ch * sizeof(float));
  if (second > 0U) {
    memcpy(r->buf, in + (size_t)first * ch * sizeof(float),
           (size_t)second * ch * sizeof(float));
  }
  atomic_store_explicit(&r->write_frame, w + to_write, memory_order_release);
  return (int32_t)to_write;
}

static uint32_t ring_read_f32(jni_audio_ring_t *r, float *dst,
                              uint32_t frame_count) {
  uint32_t rd;
  uint32_t w;
  uint32_t avail;
  uint32_t to_read;
  uint32_t idx;
  uint32_t first;
  uint32_t second;
  size_t ch;
  uint32_t seq;
  if (r == NULL || r->buf == NULL || dst == NULL || frame_count == 0U) {
    return 0U;
  }
  ch = (size_t)r->channels;
  rd = atomic_load_explicit(&r->read_frame, memory_order_relaxed);
  w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  avail = (uint32_t)(w - rd);
  to_read = frame_count < avail ? frame_count : avail;
  if (to_read > 0U) {
    idx = rd & r->mask;
    first = r->capacity_frames - idx;
    if (first > to_read) {
      first = to_read;
    }
    second = to_read - first;
    memcpy(dst, r->buf + (size_t)idx * ch, (size_t)first * ch * sizeof(float));
    if (second > 0U) {
      memcpy(dst + (size_t)first * ch, r->buf,
             (size_t)second * ch * sizeof(float));
    }
    atomic_store_explicit(&r->read_frame, rd + to_read, memory_order_release);
  }
  if (to_read < frame_count) {
    size_t silence_floats = (size_t)(frame_count - to_read) * ch;
    memset(dst + (size_t)to_read * ch, 0, silence_floats * sizeof(float));
    atomic_fetch_add_explicit(&r->underrun_callbacks, 1U, memory_order_relaxed);
  }
  seq = atomic_load_explicit(&r->rendered_seq, memory_order_relaxed);
  atomic_store_explicit(&r->rendered_seq, seq + 1U, memory_order_release);
  r->rendered_frames += (uint64_t)to_read;
  atomic_store_explicit(&r->rendered_seq, seq + 2U, memory_order_release);
  return to_read;
}

int32_t jni_aaudio_ring_self_test(void) {
  jni_audio_ring_t r;
  float in[512 * 2];
  float out[300 * 2];
  int32_t i;
  int32_t w1;
  int32_t w2;
  uint32_t r1;
  uint32_t r2;
  if (ring_init(&r, 256, 2) != 0) {
    return 0;
  }
  if (r.capacity_frames != 256U || ring_available_write(&r) != 256U) {
    ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 512 * 2; i++) {
    in[i] = (float)i * 0.25f;
  }
  w1 = ring_write_raw(&r, in, 200);
  if (w1 != 200 || ring_buffered(&r) != 200U ||
      ring_available_write(&r) != 56U) {
    ring_destroy(&r);
    return 0;
  }
  w2 = ring_write_raw(&r, in + 200 * 2, 100);
  if (w2 != 56 || ring_buffered(&r) != 256U ||
      ring_available_write(&r) != 0U) {
    ring_destroy(&r);
    return 0;
  }
  r1 = ring_read_f32(&r, out, 150U);
  if (r1 != 150U || ring_buffered(&r) != 106U) {
    ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 150 * 2; i++) {
    if (out[i] != in[i]) {
      ring_destroy(&r);
      return 0;
    }
  }
  /* Wrap-around write across the end of the 256-frame ring. */
  if (ring_write_raw(&r, in + 256 * 2, 120) != 120 ||
      ring_buffered(&r) != 226U) {
    ring_destroy(&r);
    return 0;
  }
  /* Read more than buffered to verify zero-filled underrun tail. */
  r2 = ring_read_f32(&r, out, 250U);
  if (r2 != 226U || ring_buffered(&r) != 0U) {
    ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 106 * 2; i++) {
    if (out[i] != in[150 * 2 + i]) {
      ring_destroy(&r);
      return 0;
    }
  }
  for (i = 0; i < 120 * 2; i++) {
    if (out[106 * 2 + i] != in[256 * 2 + i]) {
      ring_destroy(&r);
      return 0;
    }
  }
  for (i = 226 * 2; i < 250 * 2; i++) {
    if (out[i] != 0.0f) {
      ring_destroy(&r);
      return 0;
    }
  }
  if (ring_load_rendered(&r) != 376ULL ||
      atomic_load_explicit(&r.underrun_callbacks, memory_order_relaxed) != 1U) {
    ring_destroy(&r);
    return 0;
  }
  if (ring_write_raw(&r, in, 10) != 10) {
    ring_destroy(&r);
    return 0;
  }
  ring_reset(&r);
  if (ring_buffered(&r) != 0U) {
    ring_destroy(&r);
    return 0;
  }
  ring_destroy(&r);
  return 1;
}

#ifdef __ANDROID__

#include <aaudio/AAudio.h>
#include <dlfcn.h>
#include <pthread.h>

#include "runtime.h"

typedef struct {
  int ready;
  void *lib;
  aaudio_result_t (*createStreamBuilder)(AAudioStreamBuilder **);
  void (*builderSetSampleRate)(AAudioStreamBuilder *, int32_t);
  void (*builderSetChannelCount)(AAudioStreamBuilder *, int32_t);
  void (*builderSetFormat)(AAudioStreamBuilder *, aaudio_format_t);
  void (*builderSetSharingMode)(AAudioStreamBuilder *, aaudio_sharing_mode_t);
  void (*builderSetDirection)(AAudioStreamBuilder *, aaudio_direction_t);
  void (*builderSetPerformanceMode)(AAudioStreamBuilder *,
                                    aaudio_performance_mode_t);
  void (*builderSetUsage)(AAudioStreamBuilder *, aaudio_usage_t);
  void (*builderSetContentType)(AAudioStreamBuilder *, aaudio_content_type_t);
  void (*builderSetDataCallback)(AAudioStreamBuilder *,
                                 AAudioStream_dataCallback, void *);
  void (*builderSetErrorCallback)(AAudioStreamBuilder *,
                                  AAudioStream_errorCallback, void *);
  aaudio_result_t (*builderOpenStream)(AAudioStreamBuilder *, AAudioStream **);
  aaudio_result_t (*builderDelete)(AAudioStreamBuilder *);
  aaudio_result_t (*streamClose)(AAudioStream *);
  aaudio_result_t (*streamRequestStart)(AAudioStream *);
  aaudio_result_t (*streamRequestPause)(AAudioStream *);
  aaudio_result_t (*streamRequestFlush)(AAudioStream *);
  aaudio_result_t (*streamRequestStop)(AAudioStream *);
  aaudio_result_t (*streamSetBufferSizeInFrames)(AAudioStream *, int32_t);
  int32_t (*streamGetFramesPerBurst)(AAudioStream *);
  int32_t (*streamGetBufferCapacityInFrames)(AAudioStream *);
  int32_t (*streamGetXRunCount)(AAudioStream *);
  int32_t (*streamGetSampleRate)(AAudioStream *);
  int32_t (*streamGetChannelCount)(AAudioStream *);
  aaudio_performance_mode_t (*streamGetPerformanceMode)(AAudioStream *);
  int64_t (*streamGetFramesRead)(AAudioStream *);
  aaudio_result_t (*streamGetTimestamp)(AAudioStream *, clockid_t, int64_t *,
                                        int64_t *);
  aaudio_stream_state_t (*streamGetState)(AAudioStream *);
  aaudio_result_t (*streamWaitForStateChange)(AAudioStream *,
                                              aaudio_stream_state_t,
                                              aaudio_stream_state_t *, int64_t);
} jni_aaudio_api_t;

static jni_aaudio_api_t g_aaudio;
static pthread_once_t g_aaudio_once = PTHREAD_ONCE_INIT;

static int load_sym(void *lib, const char *name, void *fn_slot, size_t sz) {
  void *sym = dlsym(lib, name);
  if (sym == NULL) {
    return 0;
  }
  memcpy(fn_slot, &sym, sz);
  return 1;
}

static void init_aaudio_api(void) {
  void *lib = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
  if (lib == NULL) {
    return;
  }
  if (!load_sym(lib, "AAudio_createStreamBuilder",
                &g_aaudio.createStreamBuilder,
                sizeof(g_aaudio.createStreamBuilder)) ||
      !load_sym(lib, "AAudioStreamBuilder_setSampleRate",
                &g_aaudio.builderSetSampleRate,
                sizeof(g_aaudio.builderSetSampleRate)) ||
      !load_sym(lib, "AAudioStreamBuilder_setChannelCount",
                &g_aaudio.builderSetChannelCount,
                sizeof(g_aaudio.builderSetChannelCount)) ||
      !load_sym(lib, "AAudioStreamBuilder_setFormat",
                &g_aaudio.builderSetFormat,
                sizeof(g_aaudio.builderSetFormat)) ||
      !load_sym(lib, "AAudioStreamBuilder_setSharingMode",
                &g_aaudio.builderSetSharingMode,
                sizeof(g_aaudio.builderSetSharingMode)) ||
      !load_sym(lib, "AAudioStreamBuilder_setDirection",
                &g_aaudio.builderSetDirection,
                sizeof(g_aaudio.builderSetDirection)) ||
      !load_sym(lib, "AAudioStreamBuilder_setPerformanceMode",
                &g_aaudio.builderSetPerformanceMode,
                sizeof(g_aaudio.builderSetPerformanceMode)) ||
      !load_sym(lib, "AAudioStreamBuilder_setDataCallback",
                &g_aaudio.builderSetDataCallback,
                sizeof(g_aaudio.builderSetDataCallback)) ||
      !load_sym(lib, "AAudioStreamBuilder_setErrorCallback",
                &g_aaudio.builderSetErrorCallback,
                sizeof(g_aaudio.builderSetErrorCallback)) ||
      !load_sym(lib, "AAudioStreamBuilder_openStream",
                &g_aaudio.builderOpenStream,
                sizeof(g_aaudio.builderOpenStream)) ||
      !load_sym(lib, "AAudioStreamBuilder_delete", &g_aaudio.builderDelete,
                sizeof(g_aaudio.builderDelete)) ||
      !load_sym(lib, "AAudioStream_close", &g_aaudio.streamClose,
                sizeof(g_aaudio.streamClose)) ||
      !load_sym(lib, "AAudioStream_requestStart", &g_aaudio.streamRequestStart,
                sizeof(g_aaudio.streamRequestStart)) ||
      !load_sym(lib, "AAudioStream_requestPause", &g_aaudio.streamRequestPause,
                sizeof(g_aaudio.streamRequestPause)) ||
      !load_sym(lib, "AAudioStream_requestFlush", &g_aaudio.streamRequestFlush,
                sizeof(g_aaudio.streamRequestFlush)) ||
      !load_sym(lib, "AAudioStream_requestStop", &g_aaudio.streamRequestStop,
                sizeof(g_aaudio.streamRequestStop)) ||
      !load_sym(lib, "AAudioStream_setBufferSizeInFrames",
                &g_aaudio.streamSetBufferSizeInFrames,
                sizeof(g_aaudio.streamSetBufferSizeInFrames)) ||
      !load_sym(lib, "AAudioStream_getFramesPerBurst",
                &g_aaudio.streamGetFramesPerBurst,
                sizeof(g_aaudio.streamGetFramesPerBurst)) ||
      !load_sym(lib, "AAudioStream_getBufferCapacityInFrames",
                &g_aaudio.streamGetBufferCapacityInFrames,
                sizeof(g_aaudio.streamGetBufferCapacityInFrames)) ||
      !load_sym(lib, "AAudioStream_getXRunCount", &g_aaudio.streamGetXRunCount,
                sizeof(g_aaudio.streamGetXRunCount)) ||
      !load_sym(lib, "AAudioStream_getSampleRate",
                &g_aaudio.streamGetSampleRate,
                sizeof(g_aaudio.streamGetSampleRate)) ||
      !load_sym(lib, "AAudioStream_getChannelCount",
                &g_aaudio.streamGetChannelCount,
                sizeof(g_aaudio.streamGetChannelCount)) ||
      !load_sym(lib, "AAudioStream_getPerformanceMode",
                &g_aaudio.streamGetPerformanceMode,
                sizeof(g_aaudio.streamGetPerformanceMode)) ||
      !load_sym(lib, "AAudioStream_getFramesRead", &g_aaudio.streamGetFramesRead,
                sizeof(g_aaudio.streamGetFramesRead)) ||
      !load_sym(lib, "AAudioStream_getTimestamp", &g_aaudio.streamGetTimestamp,
                sizeof(g_aaudio.streamGetTimestamp))) {
    dlclose(lib);
    memset(&g_aaudio, 0, sizeof(g_aaudio));
    return;
  }
  (void)load_sym(lib, "AAudioStreamBuilder_setUsage",
                 &g_aaudio.builderSetUsage, sizeof(g_aaudio.builderSetUsage));
  (void)load_sym(lib, "AAudioStreamBuilder_setContentType",
                 &g_aaudio.builderSetContentType,
                 sizeof(g_aaudio.builderSetContentType));
  (void)load_sym(lib, "AAudioStream_getState", &g_aaudio.streamGetState,
                 sizeof(g_aaudio.streamGetState));
  (void)load_sym(lib, "AAudioStream_waitForStateChange",
                 &g_aaudio.streamWaitForStateChange,
                 sizeof(g_aaudio.streamWaitForStateChange));
  g_aaudio.lib = lib;
  g_aaudio.ready = 1;
}

static const jni_aaudio_api_t *ensure_aaudio(void) {
  pthread_once(&g_aaudio_once, init_aaudio_api);
  return g_aaudio.ready ? &g_aaudio : NULL;
}

typedef struct {
  AAudioStream *stream;
  jni_audio_ring_t ring;
  int32_t sample_rate;
  int32_t channels;
  int32_t frames_per_burst;
  int32_t is_low_latency;
  _Atomic int32_t state;
} jni_aaudio_stream_t;

static aaudio_data_callback_result_t aaudio_data_cb(AAudioStream *stream,
                                                    void *user_data,
                                                    void *audio_data,
                                                    int32_t num_frames) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)user_data;
  (void)stream;
  if (ctx == NULL || audio_data == NULL || num_frames <= 0) {
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }
  (void)ring_read_f32(&ctx->ring, (float *)audio_data, (uint32_t)num_frames);
  return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static void aaudio_error_cb(AAudioStream *stream, void *user_data,
                            aaudio_result_t error) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)user_data;
  (void)stream;
  (void)error;
  if (ctx != NULL) {
    atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_DISCONNECTED,
                          memory_order_release);
  }
}

static int64_t monotonic_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static AAudioStream *open_aaudio_stream(const jni_aaudio_api_t *api,
                                        jni_aaudio_stream_t *ctx,
                                        int32_t sample_rate, int32_t channels,
                                        aaudio_performance_mode_t perf_mode) {
  AAudioStreamBuilder *builder = NULL;
  AAudioStream *stream = NULL;
  aaudio_result_t res;
  if (api->createStreamBuilder(&builder) != AAUDIO_OK || builder == NULL) {
    return NULL;
  }
  if (sample_rate > 0) {
    api->builderSetSampleRate(builder, sample_rate);
  }
  api->builderSetChannelCount(builder, channels);
  api->builderSetFormat(builder, AAUDIO_FORMAT_PCM_FLOAT);
  api->builderSetDirection(builder, AAUDIO_DIRECTION_OUTPUT);
  api->builderSetSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
  api->builderSetPerformanceMode(builder, perf_mode);
  if (api->builderSetUsage != NULL) {
    api->builderSetUsage(builder, AAUDIO_USAGE_MEDIA);
  }
  if (api->builderSetContentType != NULL) {
    api->builderSetContentType(builder, AAUDIO_CONTENT_TYPE_MUSIC);
  }
  api->builderSetDataCallback(builder, aaudio_data_cb, ctx);
  api->builderSetErrorCallback(builder, aaudio_error_cb, ctx);
  res = api->builderOpenStream(builder, &stream);
  api->builderDelete(builder);
  if (res != AAUDIO_OK || stream == NULL) {
    return NULL;
  }
  return stream;
}

int32_t jni_aaudio_supported(void) {
  return ensure_aaudio() != NULL ? 1 : 0;
}

uint64_t jni_aaudio_open(int32_t sample_rate, int32_t channels,
                         int32_t ring_capacity_frames, int32_t low_latency) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  AAudioStream *stream = NULL;
  int32_t actual_channels;
  int32_t actual_rate;
  int32_t burst;
  int32_t cap;
  if (api == NULL || channels <= 0 || channels > 8 || sample_rate < 0) {
    return 0ULL;
  }
  ctx = (jni_aaudio_stream_t *)calloc(1, sizeof(jni_aaudio_stream_t));
  if (ctx == NULL) {
    return 0ULL;
  }
  atomic_init(&ctx->state, JNI_AAUDIO_STATE_OPEN);
  {
    JNI_GIL_RELEASE_SCOPE;
    aaudio_performance_mode_t mode =
        low_latency ? AAUDIO_PERFORMANCE_MODE_LOW_LATENCY
                    : AAUDIO_PERFORMANCE_MODE_NONE;
    stream = open_aaudio_stream(api, ctx, sample_rate, channels, mode);
    if (stream == NULL && low_latency) {
      stream = open_aaudio_stream(api, ctx, sample_rate, channels,
                                  AAUDIO_PERFORMANCE_MODE_NONE);
    }
    if (stream != NULL) {
      actual_channels = api->streamGetChannelCount(stream);
      actual_rate = api->streamGetSampleRate(stream);
      burst = api->streamGetFramesPerBurst(stream);
      cap = api->streamGetBufferCapacityInFrames(stream);
      if (burst > 0 && cap > 0) {
        int32_t target = burst * 2;
        if (target > cap) {
          target = cap;
        }
        (void)api->streamSetBufferSizeInFrames(stream, target);
      }
      ctx->is_low_latency =
          api->streamGetPerformanceMode(stream) ==
                  AAUDIO_PERFORMANCE_MODE_LOW_LATENCY
              ? 1
              : 0;
      ctx->sample_rate = actual_rate > 0 ? actual_rate : sample_rate;
      ctx->channels = actual_channels > 0 ? actual_channels : channels;
      ctx->frames_per_burst = burst > 0 ? burst : 256;
    }
  }
  if (stream == NULL) {
    free(ctx);
    return 0ULL;
  }
  if (ring_init(&ctx->ring, ring_capacity_frames, ctx->channels) != 0) {
    JNI_GIL_RELEASE_SCOPE;
    (void)api->streamClose(stream);
    free(ctx);
    return 0ULL;
  }
  ctx->stream = stream;
  return (uint64_t)(uintptr_t)ctx;
}

int32_t jni_aaudio_start(uint64_t handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  aaudio_result_t res;
  if (api == NULL || ctx == NULL || ctx->stream == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    res = api->streamRequestStart(ctx->stream);
  }
  if (res != AAUDIO_OK) {
    return (int32_t)res;
  }
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_RUNNING,
                        memory_order_release);
  return 0;
}

int32_t jni_aaudio_pause(uint64_t handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  aaudio_result_t res;
  int32_t cur;
  if (api == NULL || ctx == NULL || ctx->stream == NULL) {
    return -1;
  }
  cur = atomic_load_explicit(&ctx->state, memory_order_acquire);
  if (cur == JNI_AAUDIO_STATE_PAUSED) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    res = api->streamRequestPause(ctx->stream);
    if (res == AAUDIO_OK && api->streamGetState != NULL &&
        api->streamWaitForStateChange != NULL) {
      aaudio_stream_state_t st = api->streamGetState(ctx->stream);
      if (st == AAUDIO_STREAM_STATE_PAUSING) {
        aaudio_stream_state_t next = st;
        (void)api->streamWaitForStateChange(ctx->stream, st, &next,
                                            200LL * 1000000LL);
      }
    }
  }
  if (res != AAUDIO_OK) {
    return (int32_t)res;
  }
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_PAUSED,
                        memory_order_release);
  return 0;
}

int32_t jni_aaudio_resume(uint64_t handle) {
  return jni_aaudio_start(handle);
}

int32_t jni_aaudio_flush(uint64_t handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  aaudio_result_t res = AAUDIO_OK;
  int32_t cur;
  if (api == NULL || ctx == NULL || ctx->stream == NULL) {
    return -1;
  }
  cur = atomic_load_explicit(&ctx->state, memory_order_acquire);
  if (cur != JNI_AAUDIO_STATE_RUNNING) {
    JNI_GIL_RELEASE_SCOPE;
    res = api->streamRequestFlush(ctx->stream);
  }
  ring_reset(&ctx->ring);
  return res == AAUDIO_OK ? 0 : (int32_t)res;
}

void jni_aaudio_close(uint64_t handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  AAudioStream *stream;
  if (ctx == NULL) {
    return;
  }
  stream = ctx->stream;
  ctx->stream = NULL;
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_CLOSED,
                        memory_order_release);
  if (api != NULL && stream != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    (void)api->streamRequestStop(stream);
    (void)api->streamClose(stream);
  }
  ring_destroy(&ctx->ring);
  free(ctx);
}

int32_t jni_aaudio_push_f32(uint64_t handle, float *samples,
                            int32_t frame_offset, int32_t frame_count) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  int32_t total_floats;
  int64_t start_float;
  int64_t need_floats;
  if (ctx == NULL || samples == NULL || frame_offset < 0 || frame_count < 0) {
    return -1;
  }
  if (frame_count == 0) {
    return 0;
  }
  total_floats = (int32_t)Moonbit_array_length(samples);
  start_float = (int64_t)frame_offset * (int64_t)ctx->channels;
  need_floats = (int64_t)frame_count * (int64_t)ctx->channels;
  if (start_float > (int64_t)total_floats ||
      need_floats > (int64_t)total_floats - start_float) {
    return -1;
  }
  return ring_write_raw(&ctx->ring, samples + start_float, frame_count);
}

int32_t jni_aaudio_push_f32_bytes(uint64_t handle, moonbit_bytes_t pcm,
                                  int32_t byte_offset, int32_t frame_count) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  int32_t total_bytes;
  int64_t need_bytes;
  if (ctx == NULL || pcm == NULL || byte_offset < 0 || frame_count < 0) {
    return -1;
  }
  if (frame_count == 0) {
    return 0;
  }
  total_bytes = (int32_t)Moonbit_array_length(pcm);
  need_bytes = (int64_t)frame_count * (int64_t)ctx->channels * 4LL;
  if ((int64_t)byte_offset > (int64_t)total_bytes ||
      need_bytes > (int64_t)total_bytes - (int64_t)byte_offset) {
    return -1;
  }
  return ring_write_raw(&ctx->ring, pcm + byte_offset, frame_count);
}

int32_t jni_aaudio_sample_rate(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? ctx->sample_rate : -1;
}

int32_t jni_aaudio_channels(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? ctx->channels : -1;
}

int32_t jni_aaudio_frames_per_burst(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? ctx->frames_per_burst : -1;
}

int32_t jni_aaudio_ring_capacity(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? (int32_t)ctx->ring.capacity_frames : -1;
}

int32_t jni_aaudio_buffered_frames(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? (int32_t)ring_buffered(&ctx->ring) : -1;
}

int32_t jni_aaudio_available_write_frames(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? (int32_t)ring_available_write(&ctx->ring) : -1;
}

int32_t jni_aaudio_is_low_latency(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  return ctx != NULL ? ctx->is_low_latency : 0;
}

int32_t jni_aaudio_state(uint64_t handle) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  if (ctx == NULL) {
    return JNI_AAUDIO_STATE_CLOSED;
  }
  return atomic_load_explicit(&ctx->state, memory_order_acquire);
}

int32_t jni_aaudio_xrun_count(uint64_t handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  if (api == NULL || ctx == NULL || ctx->stream == NULL) {
    return -1;
  }
  return api->streamGetXRunCount(ctx->stream);
}

int32_t jni_aaudio_frame_clock(uint64_t handle, int64_t *out_fields) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)(uintptr_t)handle;
  int64_t pos = 0;
  int64_t ts = 0;
  int64_t hw_read;
  uint64_t rendered;
  int32_t xruns;
  if (api == NULL || ctx == NULL || ctx->stream == NULL || out_fields == NULL) {
    return -1;
  }
  rendered = ring_load_rendered(&ctx->ring);
  hw_read = api->streamGetFramesRead(ctx->stream);
  xruns = api->streamGetXRunCount(ctx->stream);
  if (api->streamGetTimestamp(ctx->stream, CLOCK_MONOTONIC, &pos, &ts) !=
          AAUDIO_OK ||
      pos < 0 || ts <= 0) {
    pos = hw_read > (int64_t)rendered ? hw_read : (int64_t)rendered;
    ts = monotonic_ns();
  }
  out_fields[0] = pos;
  out_fields[1] = ts;
  out_fields[2] = (int64_t)ctx->sample_rate;
  out_fields[3] = (int64_t)ring_buffered(&ctx->ring);
  out_fields[4] = (int64_t)rendered;
  out_fields[5] = (int64_t)(xruns >= 0 ? xruns : 0);
  return 0;
}

#else

int32_t jni_aaudio_supported(void) { return 0; }

uint64_t jni_aaudio_open(int32_t sample_rate, int32_t channels,
                         int32_t ring_capacity_frames, int32_t low_latency) {
  (void)sample_rate;
  (void)channels;
  (void)ring_capacity_frames;
  (void)low_latency;
  return 0ULL;
}

int32_t jni_aaudio_start(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_pause(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_resume(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_flush(uint64_t handle) {
  (void)handle;
  return -1;
}

void jni_aaudio_close(uint64_t handle) { (void)handle; }

int32_t jni_aaudio_push_f32(uint64_t handle, float *samples,
                            int32_t frame_offset, int32_t frame_count) {
  (void)handle;
  (void)samples;
  (void)frame_offset;
  (void)frame_count;
  return -1;
}

int32_t jni_aaudio_push_f32_bytes(uint64_t handle, moonbit_bytes_t pcm,
                                  int32_t byte_offset, int32_t frame_count) {
  (void)handle;
  (void)pcm;
  (void)byte_offset;
  (void)frame_count;
  return -1;
}

int32_t jni_aaudio_sample_rate(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_channels(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_frames_per_burst(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_ring_capacity(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_buffered_frames(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_available_write_frames(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_is_low_latency(uint64_t handle) {
  (void)handle;
  return 0;
}

int32_t jni_aaudio_state(uint64_t handle) {
  (void)handle;
  return JNI_AAUDIO_STATE_CLOSED;
}

int32_t jni_aaudio_xrun_count(uint64_t handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_frame_clock(uint64_t handle, int64_t *out_fields) {
  (void)handle;
  if (out_fields != NULL) {
    memset(out_fields, 0, 6U * sizeof(int64_t));
  }
  return -1;
}

#endif
