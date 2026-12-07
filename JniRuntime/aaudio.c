#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "moonbit.h"
#include "jni_common.h"

#define JNI_AAUDIO_STATE_OPEN 0
#define JNI_AAUDIO_STATE_RUNNING 1
#define JNI_AAUDIO_STATE_PAUSED 2
#define JNI_AAUDIO_STATE_CLOSED 3
#define JNI_AAUDIO_STATE_DISCONNECTED 4

#define JNI_AAUDIO_MIN_RING_FRAMES 256
#define JNI_AAUDIO_MAX_RING_FRAMES (1 << 24)

/*
 * Lock-free SPSC ring buffer for interleaved float32 PCM frames.
 * Uses 32-bit atomic frame cursors (capacity <= 2^24) and atomic 64-bit
 * rendered_frames counter (eliminates C11 data race from non-atomic seqlock).
 */
typedef struct {
  float *buf;
  uint32_t capacity_frames;
  uint32_t mask;
  int32_t channels;
  _Atomic uint32_t write_frame;
  _Atomic uint32_t read_frame;
  _Atomic uint32_t underrun_callbacks;
  _Atomic uint64_t rendered_frames;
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
  atomic_init(&r->rendered_frames, 0ULL);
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
  uint32_t used = (uint32_t)(w - rd);
  return used <= r->capacity_frames ? used : 0U;
}

static uint32_t ring_available_write(const jni_audio_ring_t *r) {
  uint32_t w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  uint32_t rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  uint32_t used = (uint32_t)(w - rd);
  return used <= r->capacity_frames ? (r->capacity_frames - used) : 0U;
}

static void ring_reset(jni_audio_ring_t *r) {
  uint32_t rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  atomic_store_explicit(&r->write_frame, rd, memory_order_release);
}

static uint64_t ring_load_rendered(const jni_audio_ring_t *r) {
  return atomic_load_explicit(&r->rendered_frames, memory_order_acquire);
}

static int32_t ring_write_raw(jni_audio_ring_t *r, const void *src_bytes,
                              int32_t frame_count) {
  uint32_t w;
  uint32_t rd;
  uint32_t used;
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
  used = (uint32_t)(w - rd);
  /* Clamp against unsigned wraparound if a concurrent reset/overflow occurred. */
  avail = used <= r->capacity_frames ? (r->capacity_frames - used) : 0U;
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
  if (r == NULL || r->buf == NULL || dst == NULL || frame_count == 0U) {
    return 0U;
  }
  ch = (size_t)r->channels;
  rd = atomic_load_explicit(&r->read_frame, memory_order_relaxed);
  w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  avail = (uint32_t)(w - rd);
  if (avail > r->capacity_frames) {
    avail = 0U;
  }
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
  atomic_fetch_add_explicit(&r->rendered_frames, (uint64_t)to_read,
                            memory_order_release);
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
  /* Simulate corrupted cursor gap > capacity (e.g. wraparound): write/read must
   * clamp safely to 0 without overflowing r.buf. */
  atomic_store_explicit(&r.read_frame, 1000U, memory_order_release);
  atomic_store_explicit(&r.write_frame, 999U, memory_order_release);
  if (ring_write_raw(&r, in, 64) != 0 || ring_read_f32(&r, out, 8U) != 0U) {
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
  _Atomic int32_t refs;
  pthread_mutex_t ctrl_mu;
  AAudioStream *stream;
  jni_audio_ring_t ring;
  int32_t sample_rate;
  int32_t channels;
  int32_t frames_per_burst;
  int32_t is_low_latency;
  _Atomic int32_t state;
} jni_aaudio_stream_t;

typedef struct {
  jni_aaudio_stream_t *ctx;
} jni_aaudio_obj_t;

static int aaudio_ctx_try_retain(jni_aaudio_stream_t *ctx) {
  int32_t cur;
  if (ctx == NULL) {
    return 0;
  }
  cur = atomic_load_explicit(&ctx->refs, memory_order_relaxed);
  while (cur > 0) {
    if (atomic_compare_exchange_weak_explicit(
            &ctx->refs, &cur, cur + 1, memory_order_acq_rel,
            memory_order_relaxed)) {
      return 1;
    }
  }
  return 0;
}

static void aaudio_ctx_release(jni_aaudio_stream_t *ctx) {
  if (ctx == NULL) {
    return;
  }
  if (atomic_fetch_sub_explicit(&ctx->refs, 1, memory_order_acq_rel) == 1) {
    ring_destroy(&ctx->ring);
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
  }
}

static jni_aaudio_stream_t *aaudio_retain_from_handle(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  jni_aaudio_stream_t *ctx;
  if (o == NULL || o->ctx == NULL) {
    return NULL;
  }
  ctx = o->ctx;
  if (atomic_load_explicit(&ctx->state, memory_order_acquire) ==
      JNI_AAUDIO_STATE_CLOSED) {
    return NULL;
  }
  if (!aaudio_ctx_try_retain(ctx)) {
    return NULL;
  }
  return ctx;
}

static void aaudio_dispose_ctx(void *arg) {
  jni_aaudio_stream_t *ctx = (jni_aaudio_stream_t *)arg;
  const jni_aaudio_api_t *api;
  if (ctx == NULL) {
    return;
  }
  api = ensure_aaudio();
  pthread_mutex_lock(&ctx->ctrl_mu);
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_CLOSED,
                        memory_order_release);
  if (api != NULL && ctx->stream != NULL) {
    AAudioStream *stream = ctx->stream;
    ctx->stream = NULL;
    (void)api->streamRequestStop(stream);
    (void)api->streamClose(stream);
  } else {
    ctx->stream = NULL;
  }
  pthread_mutex_unlock(&ctx->ctrl_mu);
  aaudio_ctx_release(ctx);
}

static void aaudio_finalize(void *p) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)p;
  if (o != NULL && o->ctx != NULL) {
    jni_aaudio_stream_t *ctx = o->ctx;
    o->ctx = NULL;
    atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_CLOSED,
                          memory_order_release);
    /* Never block or release the GIL inside a GC finalizer. */
    jni_async_dispose_enqueue(aaudio_dispose_ctx, ctx);
  }
}

static void *make_aaudio_obj(jni_aaudio_stream_t *ctx) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)moonbit_make_external_object(
      aaudio_finalize, sizeof(jni_aaudio_obj_t));
  o->ctx = ctx;
  return o;
}

/* Real-time callback: NEVER locks ctrl_mu, NEVER touches GIL or MoonBit heap. */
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

void *jni_aaudio_open(int32_t sample_rate, int32_t channels,
                      int32_t ring_capacity_frames, int32_t low_latency) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  AAudioStream *stream = NULL;
  int32_t actual_channels;
  int32_t actual_rate;
  int32_t burst;
  int32_t cap;
  if (api == NULL || channels <= 0 || channels > 8 || sample_rate < 0 ||
      ring_capacity_frames <= 0) {
    return make_aaudio_obj(NULL);
  }
  ctx = (jni_aaudio_stream_t *)calloc(1, sizeof(jni_aaudio_stream_t));
  if (ctx == NULL) {
    return make_aaudio_obj(NULL);
  }
  atomic_init(&ctx->refs, 1);
  pthread_mutex_init(&ctx->ctrl_mu, NULL);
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
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
    return make_aaudio_obj(NULL);
  }
  if (ring_init(&ctx->ring, ring_capacity_frames, ctx->channels) != 0) {
    {
      JNI_GIL_RELEASE_SCOPE;
      (void)api->streamClose(stream);
    }
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
    return make_aaudio_obj(NULL);
  }
  ctx->stream = stream;
  return make_aaudio_obj(ctx);
}

int32_t jni_aaudio_is_closed(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  if (o == NULL || o->ctx == NULL) {
    return 1;
  }
  return atomic_load_explicit(&o->ctx->state, memory_order_acquire) ==
                 JNI_AAUDIO_STATE_CLOSED
             ? 1
             : 0;
}

int32_t jni_aaudio_start(void *handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL &&
        atomic_load_explicit(&ctx->state, memory_order_acquire) !=
            JNI_AAUDIO_STATE_CLOSED) {
      aaudio_result_t res = api->streamRequestStart(ctx->stream);
      if (res == AAUDIO_OK) {
        atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_RUNNING,
                              memory_order_release);
        rc = 0;
      } else {
        rc = (int32_t)res;
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_ctx_release(ctx);
  return rc;
}

int32_t jni_aaudio_pause(void *handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      int32_t cur = atomic_load_explicit(&ctx->state, memory_order_acquire);
      if (cur == JNI_AAUDIO_STATE_PAUSED) {
        rc = 0;
      } else if (cur != JNI_AAUDIO_STATE_CLOSED) {
        aaudio_result_t res = api->streamRequestPause(ctx->stream);
        if (res == AAUDIO_OK && api->streamGetState != NULL &&
            api->streamWaitForStateChange != NULL) {
          aaudio_stream_state_t st = api->streamGetState(ctx->stream);
          if (st == AAUDIO_STREAM_STATE_PAUSING) {
            aaudio_stream_state_t next = st;
            (void)api->streamWaitForStateChange(ctx->stream, st, &next,
                                                200LL * 1000000LL);
          }
        }
        if (res == AAUDIO_OK) {
          atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_PAUSED,
                                memory_order_release);
          rc = 0;
        } else {
          rc = (int32_t)res;
        }
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_ctx_release(ctx);
  return rc;
}

int32_t jni_aaudio_resume(void *handle) {
  return jni_aaudio_start(handle);
}

int32_t jni_aaudio_flush(void *handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      int32_t cur = atomic_load_explicit(&ctx->state, memory_order_acquire);
      /* Reject flush while RUNNING: calling ring_reset() while the RT callback
       * is actively consuming violates SPSC cursor invariants. */
      if (cur != JNI_AAUDIO_STATE_RUNNING && cur != JNI_AAUDIO_STATE_CLOSED) {
        aaudio_result_t res = api->streamRequestFlush(ctx->stream);
        if (res == AAUDIO_OK) {
          ring_reset(&ctx->ring);
          rc = 0;
        } else {
          rc = (int32_t)res;
        }
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_ctx_release(ctx);
  return rc;
}

void jni_aaudio_close(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  jni_aaudio_stream_t *ctx;
  if (o == NULL || o->ctx == NULL) {
    return;
  }
  ctx = o->ctx;
  o->ctx = NULL;
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_STATE_CLOSED,
                        memory_order_release);
  {
    JNI_GIL_RELEASE_SCOPE;
    aaudio_dispose_ctx(ctx);
  }
}

int32_t jni_aaudio_push_f32(void *handle, float *samples,
                            int32_t frame_offset, int32_t frame_count) {
  jni_aaudio_stream_t *ctx;
  int32_t total_floats;
  int64_t start_float;
  int64_t need_floats;
  int32_t written;
  if (samples == NULL || frame_offset < 0 || frame_count < 0) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  if (frame_count == 0) {
    aaudio_ctx_release(ctx);
    return 0;
  }
  total_floats = (int32_t)Moonbit_array_length(samples);
  start_float = (int64_t)frame_offset * (int64_t)ctx->channels;
  need_floats = (int64_t)frame_count * (int64_t)ctx->channels;
  if (start_float > (int64_t)total_floats ||
      need_floats > (int64_t)total_floats - start_float) {
    aaudio_ctx_release(ctx);
    return -1;
  }
  written = ring_write_raw(&ctx->ring, samples + start_float, frame_count);
  aaudio_ctx_release(ctx);
  return written;
}

int32_t jni_aaudio_push_f32_bytes(void *handle, moonbit_bytes_t pcm,
                                  int32_t byte_offset, int32_t frame_count) {
  jni_aaudio_stream_t *ctx;
  int32_t total_bytes;
  int64_t need_bytes;
  int32_t written;
  if (pcm == NULL || byte_offset < 0 || frame_count < 0) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  if (frame_count == 0) {
    aaudio_ctx_release(ctx);
    return 0;
  }
  total_bytes = (int32_t)Moonbit_array_length(pcm);
  need_bytes = (int64_t)frame_count * (int64_t)ctx->channels * 4LL;
  if ((int64_t)byte_offset > (int64_t)total_bytes ||
      need_bytes > (int64_t)total_bytes - (int64_t)byte_offset) {
    aaudio_ctx_release(ctx);
    return -1;
  }
  written = ring_write_raw(&ctx->ring, pcm + byte_offset, frame_count);
  aaudio_ctx_release(ctx);
  return written;
}

int32_t jni_aaudio_sample_rate(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->sample_rate : -1;
}

int32_t jni_aaudio_channels(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->channels : -1;
}

int32_t jni_aaudio_frames_per_burst(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->frames_per_burst : -1;
}

int32_t jni_aaudio_ring_capacity(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? (int32_t)o->ctx->ring.capacity_frames
                                       : -1;
}

int32_t jni_aaudio_buffered_frames(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? (int32_t)ring_buffered(&o->ctx->ring)
                                       : -1;
}

int32_t jni_aaudio_available_write_frames(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL)
             ? (int32_t)ring_available_write(&o->ctx->ring)
             : -1;
}

int32_t jni_aaudio_is_low_latency(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->is_low_latency : 0;
}

int32_t jni_aaudio_state(void *handle) {
  jni_aaudio_obj_t *o = (jni_aaudio_obj_t *)handle;
  if (o == NULL || o->ctx == NULL) {
    return JNI_AAUDIO_STATE_CLOSED;
  }
  return atomic_load_explicit(&o->ctx->state, memory_order_acquire);
}

int32_t jni_aaudio_xrun_count(void *handle) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  int32_t xruns = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      xruns = api->streamGetXRunCount(ctx->stream);
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_ctx_release(ctx);
  return xruns;
}

int32_t jni_aaudio_frame_clock(void *handle, int64_t *out_fields) {
  const jni_aaudio_api_t *api = ensure_aaudio();
  jni_aaudio_stream_t *ctx;
  int64_t pos = 0;
  int64_t ts = 0;
  int64_t hw_read = 0;
  uint64_t rendered = 0;
  int32_t xruns = 0;
  int32_t buffered = 0;
  int32_t rate = 0;
  int ok = 0;
  if (api == NULL || out_fields == NULL ||
      (int32_t)Moonbit_array_length(out_fields) < 6) {
    return -1;
  }
  ctx = aaudio_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      rendered = ring_load_rendered(&ctx->ring);
      buffered = (int32_t)ring_buffered(&ctx->ring);
      rate = ctx->sample_rate;
      hw_read = api->streamGetFramesRead(ctx->stream);
      xruns = api->streamGetXRunCount(ctx->stream);
      if (api->streamGetTimestamp(ctx->stream, CLOCK_MONOTONIC, &pos, &ts) !=
              AAUDIO_OK ||
          pos < 0 || ts <= 0) {
        pos = hw_read > (int64_t)rendered ? hw_read : (int64_t)rendered;
        ts = monotonic_ns();
      }
      ok = 1;
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_ctx_release(ctx);
  if (!ok) {
    return -1;
  }
  out_fields[0] = pos;
  out_fields[1] = ts;
  out_fields[2] = (int64_t)rate;
  out_fields[3] = (int64_t)buffered;
  out_fields[4] = (int64_t)rendered;
  out_fields[5] = (int64_t)(xruns >= 0 ? xruns : 0);
  return 0;
}

#else

static void aaudio_host_noop_finalize(void *p) { (void)p; }

int32_t jni_aaudio_supported(void) { return 0; }

void *jni_aaudio_open(int32_t sample_rate, int32_t channels,
                      int32_t ring_capacity_frames, int32_t low_latency) {
  void **o = (void **)moonbit_make_external_object(aaudio_host_noop_finalize,
                                                   sizeof(void *));
  (void)sample_rate;
  (void)channels;
  (void)ring_capacity_frames;
  (void)low_latency;
  *o = NULL;
  return o;
}

int32_t jni_aaudio_is_closed(void *handle) {
  (void)handle;
  return 1;
}

int32_t jni_aaudio_start(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_pause(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_resume(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_flush(void *handle) {
  (void)handle;
  return -1;
}

void jni_aaudio_close(void *handle) { (void)handle; }

int32_t jni_aaudio_push_f32(void *handle, float *samples,
                            int32_t frame_offset, int32_t frame_count) {
  (void)handle;
  (void)samples;
  (void)frame_offset;
  (void)frame_count;
  return -1;
}

int32_t jni_aaudio_push_f32_bytes(void *handle, moonbit_bytes_t pcm,
                                  int32_t byte_offset, int32_t frame_count) {
  (void)handle;
  (void)pcm;
  (void)byte_offset;
  (void)frame_count;
  return -1;
}

int32_t jni_aaudio_sample_rate(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_channels(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_frames_per_burst(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_ring_capacity(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_buffered_frames(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_available_write_frames(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_is_low_latency(void *handle) {
  (void)handle;
  return 0;
}

int32_t jni_aaudio_state(void *handle) {
  (void)handle;
  return JNI_AAUDIO_STATE_CLOSED;
}

int32_t jni_aaudio_xrun_count(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_frame_clock(void *handle, int64_t *out_fields) {
  (void)handle;
  if (out_fields != NULL && (int32_t)Moonbit_array_length(out_fields) >= 6) {
    memset(out_fields, 0, 6U * sizeof(int64_t));
  }
  return -1;
}

#endif

typedef struct {
  jni_audio_ring_t ring;
  _Atomic int32_t stop;
  int32_t target_frames;
} jni_aaudio_tsan_ctx_t;

static void *aaudio_tsan_consumer(void *arg) {
  jni_aaudio_tsan_ctx_t *ctx = (jni_aaudio_tsan_ctx_t *)arg;
  float tmp[128 * 2];
  int32_t total = 0;
  while (total < ctx->target_frames &&
         atomic_load_explicit(&ctx->stop, memory_order_acquire) == 0) {
    uint32_t got = ring_read_f32(&ctx->ring, tmp, 64);
    total += (int32_t)got;
  }
  return NULL;
}

int32_t jni_test_aaudio_ring_tsan(int32_t iters) {
  jni_aaudio_tsan_ctx_t ctx;
  pthread_t thr;
  float chunk[64 * 2];
  int32_t i;
  uint64_t last_rendered = 0;
  if (iters <= 0) {
    return 0;
  }
  memset(&ctx, 0, sizeof(ctx));
  if (ring_init(&ctx.ring, 256, 2) != 0) {
    return 0;
  }
  atomic_init(&ctx.stop, 0);
  ctx.target_frames = iters * 32;
  for (i = 0; i < 64 * 2; i++) {
    chunk[i] = 0.25f;
  }
  if (pthread_create(&thr, NULL, aaudio_tsan_consumer, &ctx) != 0) {
    ring_destroy(&ctx.ring);
    return 0;
  }
  for (i = 0; i < iters; i++) {
    uint32_t pushed = 0;
    while (pushed < 32) {
      pushed += ring_write_raw(&ctx.ring, chunk + pushed * 2, 32 - pushed);
      uint64_t r = ring_load_rendered(&ctx.ring);
      if (r < last_rendered) {
        atomic_store_explicit(&ctx.stop, 1, memory_order_release);
        pthread_join(thr, NULL);
        ring_destroy(&ctx.ring);
        return 0;
      }
      last_rendered = r;
    }
  }
  atomic_store_explicit(&ctx.stop, 1, memory_order_release);
  pthread_join(thr, NULL);
  {
    uint64_t final_r = ring_load_rendered(&ctx.ring);
    ring_destroy(&ctx.ring);
    return final_r >= last_rendered ? 1 : 0;
  }
}
