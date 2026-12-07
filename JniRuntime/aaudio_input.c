#include <limits.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"
#include "jni_common.h"

#define JNI_AAUDIO_IN_STATE_OPEN 0
#define JNI_AAUDIO_IN_STATE_RUNNING 1
#define JNI_AAUDIO_IN_STATE_PAUSED 2
#define JNI_AAUDIO_IN_STATE_CLOSED 3
#define JNI_AAUDIO_IN_STATE_DISCONNECTED 4

#define JNI_AAUDIO_IN_MIN_RING_FRAMES 256
#define JNI_AAUDIO_IN_MAX_RING_FRAMES (1 << 24)

/*
 * Lock-free SPSC capture ring buffer for interleaved float32 PCM frames.
 * Producer: AAudio real-time input callback thread.
 * Consumer: MoonBit application thread.
 * Uses strictly 32-bit atomic cursors (capacity <= 2^24) so 32-bit
 * armeabi-v7a (ILP32) never emits __atomic_*_8 helper dependencies.
 */
typedef struct {
  float *buf;
  uint32_t capacity_frames;
  uint32_t mask;
  int32_t channels;
  _Atomic uint32_t write_frame;
  _Atomic uint32_t read_frame;
  _Atomic uint32_t overrun_callbacks;
  _Atomic uint32_t dropped_frames;
} jni_capture_ring_t;

static uint32_t cap_round_up_pow2_frames(int32_t req) {
  uint32_t cap = JNI_AAUDIO_IN_MIN_RING_FRAMES;
  uint32_t target = req > JNI_AAUDIO_IN_MIN_RING_FRAMES
                        ? (uint32_t)req
                        : (uint32_t)JNI_AAUDIO_IN_MIN_RING_FRAMES;
  if (target > (uint32_t)JNI_AAUDIO_IN_MAX_RING_FRAMES) {
    target = (uint32_t)JNI_AAUDIO_IN_MAX_RING_FRAMES;
  }
  while (cap < target && cap < (uint32_t)JNI_AAUDIO_IN_MAX_RING_FRAMES) {
    cap <<= 1U;
  }
  return cap;
}

static int cap_ring_init(jni_capture_ring_t *r, int32_t capacity_frames,
                         int32_t channels) {
  uint32_t cap;
  size_t total_floats;
  if (r == NULL || channels <= 0 || channels > 8) {
    return -1;
  }
  cap = cap_round_up_pow2_frames(capacity_frames);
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
  atomic_init(&r->overrun_callbacks, 0U);
  atomic_init(&r->dropped_frames, 0U);
  return 0;
}

static void cap_ring_destroy(jni_capture_ring_t *r) {
  if (r != NULL && r->buf != NULL) {
    free(r->buf);
    r->buf = NULL;
  }
}

static uint32_t cap_ring_available_read(const jni_capture_ring_t *r) {
  uint32_t w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  uint32_t rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  uint32_t avail = (uint32_t)(w - rd);
  return avail <= r->capacity_frames ? avail : 0U;
}

static void cap_ring_reset(jni_capture_ring_t *r) {
  uint32_t w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  atomic_store_explicit(&r->read_frame, w, memory_order_release);
}

static uint32_t cap_ring_write_f32(jni_capture_ring_t *r, const float *src,
                                   uint32_t frame_count) {
  uint32_t w;
  uint32_t rd;
  uint32_t used;
  uint32_t avail;
  uint32_t to_write;
  uint32_t idx;
  uint32_t first;
  uint32_t second;
  size_t ch;
  if (r == NULL || r->buf == NULL || src == NULL || frame_count == 0U) {
    return 0U;
  }
  ch = (size_t)r->channels;
  w = atomic_load_explicit(&r->write_frame, memory_order_relaxed);
  rd = atomic_load_explicit(&r->read_frame, memory_order_acquire);
  used = (uint32_t)(w - rd);
  /* Clamp against unsigned wraparound. */
  avail = used <= r->capacity_frames ? (r->capacity_frames - used) : 0U;
  to_write = frame_count < avail ? frame_count : avail;
  if (to_write > 0U) {
    idx = w & r->mask;
    first = r->capacity_frames - idx;
    if (first > to_write) {
      first = to_write;
    }
    second = to_write - first;
    memcpy(r->buf + (size_t)idx * ch, src, (size_t)first * ch * sizeof(float));
    if (second > 0U) {
      memcpy(r->buf, src + (size_t)first * ch,
             (size_t)second * ch * sizeof(float));
    }
    atomic_store_explicit(&r->write_frame, w + to_write, memory_order_release);
  }
  if (to_write < frame_count) {
    atomic_fetch_add_explicit(&r->overrun_callbacks, 1U, memory_order_relaxed);
    atomic_fetch_add_explicit(&r->dropped_frames, frame_count - to_write,
                              memory_order_relaxed);
  }
  return to_write;
}

static int32_t cap_ring_read_raw(jni_capture_ring_t *r, void *dst_bytes,
                                 int32_t frame_count) {
  uint32_t rd;
  uint32_t w;
  uint32_t avail;
  uint32_t to_read;
  uint32_t idx;
  uint32_t first;
  uint32_t second;
  size_t ch;
  uint8_t *out = (uint8_t *)dst_bytes;
  if (r == NULL || r->buf == NULL || dst_bytes == NULL || frame_count < 0) {
    return -1;
  }
  if (frame_count == 0) {
    return 0;
  }
  rd = atomic_load_explicit(&r->read_frame, memory_order_relaxed);
  w = atomic_load_explicit(&r->write_frame, memory_order_acquire);
  avail = (uint32_t)(w - rd);
  if (avail > r->capacity_frames) {
    avail = 0U;
  }
  if (avail == 0U) {
    return 0;
  }
  to_read = (uint32_t)frame_count < avail ? (uint32_t)frame_count : avail;
  ch = (size_t)r->channels;
  idx = rd & r->mask;
  first = r->capacity_frames - idx;
  if (first > to_read) {
    first = to_read;
  }
  second = to_read - first;
  memcpy(out, r->buf + (size_t)idx * ch, (size_t)first * ch * sizeof(float));
  if (second > 0U) {
    memcpy(out + (size_t)first * ch * sizeof(float), r->buf,
           (size_t)second * ch * sizeof(float));
  }
  atomic_store_explicit(&r->read_frame, rd + to_read, memory_order_release);
  return (int32_t)to_read;
}

int32_t jni_aaudio_input_ring_self_test(void) {
  jni_capture_ring_t r;
  float in[512 * 2];
  float out[300 * 2];
  uint8_t raw_bytes[16 * 2 * sizeof(float)];
  int32_t i;
  uint32_t w1;
  uint32_t w2;
  uint32_t w3;
  int32_t r1;
  int32_t r2;
  int32_t rb;

  if (cap_round_up_pow2_frames(0) != 256U ||
      cap_round_up_pow2_frames(256) != 256U ||
      cap_round_up_pow2_frames(300) != 512U) {
    return 0;
  }
  if (cap_ring_init(&r, 256, 2) != 0) {
    return 0;
  }
  if (r.capacity_frames != 256U || cap_ring_available_read(&r) != 0U) {
    cap_ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 512 * 2; i++) {
    in[i] = (float)i * 0.125f - 10.0f;
  }
  /* Fill 200 frames, then push 100 more -> 56 accepted, 44 dropped (1 overrun). */
  w1 = cap_ring_write_f32(&r, in, 200U);
  if (w1 != 200U || cap_ring_available_read(&r) != 200U) {
    cap_ring_destroy(&r);
    return 0;
  }
  w2 = cap_ring_write_f32(&r, in + 200 * 2, 100U);
  if (w2 != 56U || cap_ring_available_read(&r) != 256U ||
      atomic_load_explicit(&r.overrun_callbacks, memory_order_relaxed) != 1U ||
      atomic_load_explicit(&r.dropped_frames, memory_order_relaxed) != 44U) {
    cap_ring_destroy(&r);
    return 0;
  }
  /* Drain 150 frames and verify values. */
  r1 = cap_ring_read_raw(&r, out, 150);
  if (r1 != 150 || cap_ring_available_read(&r) != 106U) {
    cap_ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 150 * 2; i++) {
    if (out[i] != in[i]) {
      cap_ring_destroy(&r);
      return 0;
    }
  }
  /* Wrap-around write of 120 frames across end of 256-frame ring. */
  w3 = cap_ring_write_f32(&r, in + 256 * 2, 120U);
  if (w3 != 120U || cap_ring_available_read(&r) != 226U) {
    cap_ring_destroy(&r);
    return 0;
  }
  /* Request 250 frames -> returns exact 226 available frames. */
  r2 = cap_ring_read_raw(&r, out, 250);
  if (r2 != 226 || cap_ring_available_read(&r) != 0U) {
    cap_ring_destroy(&r);
    return 0;
  }
  for (i = 0; i < 106 * 2; i++) {
    if (out[i] != in[150 * 2 + i]) {
      cap_ring_destroy(&r);
      return 0;
    }
  }
  for (i = 0; i < 120 * 2; i++) {
    if (out[106 * 2 + i] != in[256 * 2 + i]) {
      cap_ring_destroy(&r);
      return 0;
    }
  }
  /* Byte-aligned read check. */
  if (cap_ring_write_f32(&r, in + 10 * 2, 16U) != 16U) {
    cap_ring_destroy(&r);
    return 0;
  }
  rb = cap_ring_read_raw(&r, raw_bytes, 16);
  if (rb != 16 ||
      memcmp(raw_bytes, in + 10 * 2, 16 * 2 * sizeof(float)) != 0) {
    cap_ring_destroy(&r);
    return 0;
  }
  /* Reset drains buffered frames cleanly. */
  if (cap_ring_write_f32(&r, in, 20U) != 20U) {
    cap_ring_destroy(&r);
    return 0;
  }
  cap_ring_reset(&r);
  if (cap_ring_available_read(&r) != 0U) {
    cap_ring_destroy(&r);
    return 0;
  }
  /* Simulate cursor wraparound: write/read must clamp safely without overflow. */
  atomic_store_explicit(&r.read_frame, 1000U, memory_order_release);
  atomic_store_explicit(&r.write_frame, 999U, memory_order_release);
  if (cap_ring_write_f32(&r, in, 16U) != 0U ||
      cap_ring_read_raw(&r, out, 16) != 0) {
    cap_ring_destroy(&r);
    return 0;
  }
  cap_ring_destroy(&r);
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
  void (*builderSetInputPreset)(AAudioStreamBuilder *, aaudio_input_preset_t);
  void (*builderSetDataCallback)(AAudioStreamBuilder *,
                                 AAudioStream_dataCallback, void *);
  void (*builderSetErrorCallback)(AAudioStreamBuilder *,
                                  AAudioStream_errorCallback, void *);
  aaudio_result_t (*builderOpenStream)(AAudioStreamBuilder *, AAudioStream **);
  aaudio_result_t (*builderDelete)(AAudioStreamBuilder *);
  aaudio_result_t (*streamClose)(AAudioStream *);
  aaudio_result_t (*streamRequestStart)(AAudioStream *);
  aaudio_result_t (*streamRequestPause)(AAudioStream *);
  aaudio_result_t (*streamRequestStop)(AAudioStream *);
  int32_t (*streamGetFramesPerBurst)(AAudioStream *);
  int32_t (*streamGetXRunCount)(AAudioStream *);
  int32_t (*streamGetSampleRate)(AAudioStream *);
  int32_t (*streamGetChannelCount)(AAudioStream *);
} jni_aaudio_in_api_t;

static jni_aaudio_in_api_t g_aaudio_in;
static pthread_once_t g_aaudio_in_once = PTHREAD_ONCE_INIT;

static int load_in_sym(void *lib, const char *name, void *fn_slot, size_t sz) {
  void *sym = dlsym(lib, name);
  if (sym == NULL) {
    return 0;
  }
  memcpy(fn_slot, &sym, sz);
  return 1;
}

static void init_aaudio_in_api(void) {
  void *lib = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
  if (lib == NULL) {
    return;
  }
  if (!load_in_sym(lib, "AAudio_createStreamBuilder",
                   &g_aaudio_in.createStreamBuilder,
                   sizeof(g_aaudio_in.createStreamBuilder)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setSampleRate",
                   &g_aaudio_in.builderSetSampleRate,
                   sizeof(g_aaudio_in.builderSetSampleRate)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setChannelCount",
                   &g_aaudio_in.builderSetChannelCount,
                   sizeof(g_aaudio_in.builderSetChannelCount)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setFormat",
                   &g_aaudio_in.builderSetFormat,
                   sizeof(g_aaudio_in.builderSetFormat)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setSharingMode",
                   &g_aaudio_in.builderSetSharingMode,
                   sizeof(g_aaudio_in.builderSetSharingMode)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setDirection",
                   &g_aaudio_in.builderSetDirection,
                   sizeof(g_aaudio_in.builderSetDirection)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setPerformanceMode",
                   &g_aaudio_in.builderSetPerformanceMode,
                   sizeof(g_aaudio_in.builderSetPerformanceMode)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setDataCallback",
                   &g_aaudio_in.builderSetDataCallback,
                   sizeof(g_aaudio_in.builderSetDataCallback)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_setErrorCallback",
                   &g_aaudio_in.builderSetErrorCallback,
                   sizeof(g_aaudio_in.builderSetErrorCallback)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_openStream",
                   &g_aaudio_in.builderOpenStream,
                   sizeof(g_aaudio_in.builderOpenStream)) ||
      !load_in_sym(lib, "AAudioStreamBuilder_delete",
                   &g_aaudio_in.builderDelete,
                   sizeof(g_aaudio_in.builderDelete)) ||
      !load_in_sym(lib, "AAudioStream_close", &g_aaudio_in.streamClose,
                   sizeof(g_aaudio_in.streamClose)) ||
      !load_in_sym(lib, "AAudioStream_requestStart",
                   &g_aaudio_in.streamRequestStart,
                   sizeof(g_aaudio_in.streamRequestStart)) ||
      !load_in_sym(lib, "AAudioStream_requestPause",
                   &g_aaudio_in.streamRequestPause,
                   sizeof(g_aaudio_in.streamRequestPause)) ||
      !load_in_sym(lib, "AAudioStream_requestStop",
                   &g_aaudio_in.streamRequestStop,
                   sizeof(g_aaudio_in.streamRequestStop)) ||
      !load_in_sym(lib, "AAudioStream_getFramesPerBurst",
                   &g_aaudio_in.streamGetFramesPerBurst,
                   sizeof(g_aaudio_in.streamGetFramesPerBurst)) ||
      !load_in_sym(lib, "AAudioStream_getXRunCount",
                   &g_aaudio_in.streamGetXRunCount,
                   sizeof(g_aaudio_in.streamGetXRunCount)) ||
      !load_in_sym(lib, "AAudioStream_getSampleRate",
                   &g_aaudio_in.streamGetSampleRate,
                   sizeof(g_aaudio_in.streamGetSampleRate)) ||
      !load_in_sym(lib, "AAudioStream_getChannelCount",
                   &g_aaudio_in.streamGetChannelCount,
                   sizeof(g_aaudio_in.streamGetChannelCount))) {
    dlclose(lib);
    memset(&g_aaudio_in, 0, sizeof(g_aaudio_in));
    return;
  }
  /* Optional API 28+ symbol */
  (void)load_in_sym(lib, "AAudioStreamBuilder_setInputPreset",
                    &g_aaudio_in.builderSetInputPreset,
                    sizeof(g_aaudio_in.builderSetInputPreset));
  g_aaudio_in.lib = lib;
  g_aaudio_in.ready = 1;
}

static const jni_aaudio_in_api_t *ensure_aaudio_in(void) {
  pthread_once(&g_aaudio_in_once, init_aaudio_in_api);
  return g_aaudio_in.ready ? &g_aaudio_in : NULL;
}

typedef struct {
  _Atomic int32_t refs;
  pthread_mutex_t ctrl_mu;
  AAudioStream *stream;
  jni_capture_ring_t ring;
  int32_t sample_rate;
  int32_t channels;
  int32_t frames_per_burst;
  _Atomic int32_t state;
} jni_aaudio_input_ctx_t;

typedef struct {
  jni_aaudio_input_ctx_t *ctx;
} jni_aaudio_input_obj_t;

static int aaudio_in_try_retain(jni_aaudio_input_ctx_t *ctx) {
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

static void aaudio_in_release(jni_aaudio_input_ctx_t *ctx) {
  if (ctx == NULL) {
    return;
  }
  if (atomic_fetch_sub_explicit(&ctx->refs, 1, memory_order_acq_rel) == 1) {
    cap_ring_destroy(&ctx->ring);
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
  }
}

static jni_aaudio_input_ctx_t *aaudio_in_retain_from_handle(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  jni_aaudio_input_ctx_t *ctx;
  if (o == NULL || o->ctx == NULL) {
    return NULL;
  }
  ctx = o->ctx;
  if (atomic_load_explicit(&ctx->state, memory_order_acquire) ==
      JNI_AAUDIO_IN_STATE_CLOSED) {
    return NULL;
  }
  if (!aaudio_in_try_retain(ctx)) {
    return NULL;
  }
  return ctx;
}

/* Real-time callback: NEVER locks ctrl_mu, NEVER touches GIL or MoonBit heap. */
static aaudio_data_callback_result_t aaudio_in_data_cb(AAudioStream *stream,
                                                       void *user_data,
                                                       void *audio_data,
                                                       int32_t num_frames) {
  jni_aaudio_input_ctx_t *ctx = (jni_aaudio_input_ctx_t *)user_data;
  (void)stream;
  if (ctx == NULL || audio_data == NULL || num_frames <= 0) {
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }
  (void)cap_ring_write_f32(&ctx->ring, (const float *)audio_data,
                           (uint32_t)num_frames);
  return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static void aaudio_in_error_cb(AAudioStream *stream, void *user_data,
                               aaudio_result_t error) {
  jni_aaudio_input_ctx_t *ctx = (jni_aaudio_input_ctx_t *)user_data;
  (void)stream;
  (void)error;
  if (ctx != NULL) {
    atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_DISCONNECTED,
                          memory_order_release);
  }
}

static void aaudio_input_dispose_ctx(void *arg) {
  jni_aaudio_input_ctx_t *ctx = (jni_aaudio_input_ctx_t *)arg;
  const jni_aaudio_in_api_t *api;
  if (ctx == NULL) {
    return;
  }
  api = ensure_aaudio_in();
  pthread_mutex_lock(&ctx->ctrl_mu);
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_CLOSED,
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
  aaudio_in_release(ctx);
}

static void aaudio_input_finalize(void *p) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)p;
  if (o != NULL && o->ctx != NULL) {
    jni_aaudio_input_ctx_t *ctx = o->ctx;
    o->ctx = NULL;
    atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_CLOSED,
                          memory_order_release);
    /* Never block or release the GIL inside a GC finalizer. */
    jni_async_dispose_enqueue(aaudio_input_dispose_ctx, ctx);
  }
}

static void *make_aaudio_input_obj(jni_aaudio_input_ctx_t *ctx) {
  jni_aaudio_input_obj_t *o =
      (jni_aaudio_input_obj_t *)moonbit_make_external_object(
          aaudio_input_finalize, sizeof(jni_aaudio_input_obj_t));
  o->ctx = ctx;
  return o;
}

static AAudioStream *open_aaudio_in_stream(const jni_aaudio_in_api_t *api,
                                           jni_aaudio_input_ctx_t *ctx,
                                           int32_t sample_rate,
                                           int32_t channels,
                                           aaudio_performance_mode_t perf_mode,
                                           int32_t input_preset) {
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
  api->builderSetDirection(builder, AAUDIO_DIRECTION_INPUT);
  api->builderSetSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
  api->builderSetPerformanceMode(builder, perf_mode);
  if (input_preset > 0 && api->builderSetInputPreset != NULL) {
    api->builderSetInputPreset(builder, (aaudio_input_preset_t)input_preset);
  }
  api->builderSetDataCallback(builder, aaudio_in_data_cb, ctx);
  api->builderSetErrorCallback(builder, aaudio_in_error_cb, ctx);
  res = api->builderOpenStream(builder, &stream);
  api->builderDelete(builder);
  if (res != AAUDIO_OK || stream == NULL) {
    return NULL;
  }
  return stream;
}

int32_t jni_aaudio_input_supported(void) {
  return ensure_aaudio_in() != NULL ? 1 : 0;
}

void *jni_aaudio_input_open(int32_t sample_rate, int32_t channels,
                            int32_t ring_capacity_frames, int32_t low_latency,
                            int32_t input_preset) {
  const jni_aaudio_in_api_t *api = ensure_aaudio_in();
  jni_aaudio_input_ctx_t *ctx;
  AAudioStream *stream = NULL;
  int32_t actual_channels;
  int32_t actual_rate;
  int32_t burst;
  if (api == NULL || channels <= 0 || channels > 8 || sample_rate < 0 ||
      ring_capacity_frames <= 0) {
    return make_aaudio_input_obj(NULL);
  }
  ctx = (jni_aaudio_input_ctx_t *)calloc(1, sizeof(jni_aaudio_input_ctx_t));
  if (ctx == NULL) {
    return make_aaudio_input_obj(NULL);
  }
  atomic_init(&ctx->refs, 1);
  pthread_mutex_init(&ctx->ctrl_mu, NULL);
  atomic_init(&ctx->state, JNI_AAUDIO_IN_STATE_OPEN);
  {
    JNI_GIL_RELEASE_SCOPE;
    aaudio_performance_mode_t mode =
        low_latency ? AAUDIO_PERFORMANCE_MODE_LOW_LATENCY
                    : AAUDIO_PERFORMANCE_MODE_NONE;
    stream = open_aaudio_in_stream(api, ctx, sample_rate, channels, mode,
                                   input_preset);
    if (stream == NULL && low_latency) {
      stream = open_aaudio_in_stream(api, ctx, sample_rate, channels,
                                     AAUDIO_PERFORMANCE_MODE_NONE,
                                     input_preset);
    }
    if (stream != NULL) {
      actual_channels = api->streamGetChannelCount(stream);
      actual_rate = api->streamGetSampleRate(stream);
      burst = api->streamGetFramesPerBurst(stream);
      ctx->sample_rate = actual_rate > 0 ? actual_rate : sample_rate;
      ctx->channels = actual_channels > 0 ? actual_channels : channels;
      ctx->frames_per_burst = burst > 0 ? burst : 256;
    }
  }
  if (stream == NULL) {
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
    return make_aaudio_input_obj(NULL);
  }
  if (cap_ring_init(&ctx->ring, ring_capacity_frames, ctx->channels) != 0) {
    {
      JNI_GIL_RELEASE_SCOPE;
      (void)api->streamClose(stream);
    }
    pthread_mutex_destroy(&ctx->ctrl_mu);
    free(ctx);
    return make_aaudio_input_obj(NULL);
  }
  ctx->stream = stream;
  return make_aaudio_input_obj(ctx);
}

int32_t jni_aaudio_input_start(void *handle) {
  const jni_aaudio_in_api_t *api = ensure_aaudio_in();
  jni_aaudio_input_ctx_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_in_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL &&
        atomic_load_explicit(&ctx->state, memory_order_acquire) !=
            JNI_AAUDIO_IN_STATE_CLOSED) {
      aaudio_result_t res = api->streamRequestStart(ctx->stream);
      if (res == AAUDIO_OK) {
        atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_RUNNING,
                              memory_order_release);
        rc = 0;
      } else {
        rc = (int32_t)res;
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_in_release(ctx);
  return rc;
}

int32_t jni_aaudio_input_pause(void *handle) {
  const jni_aaudio_in_api_t *api = ensure_aaudio_in();
  jni_aaudio_input_ctx_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_in_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      int32_t cur = atomic_load_explicit(&ctx->state, memory_order_acquire);
      if (cur == JNI_AAUDIO_IN_STATE_PAUSED) {
        rc = 0;
      } else if (cur != JNI_AAUDIO_IN_STATE_CLOSED) {
        aaudio_result_t res = api->streamRequestPause(ctx->stream);
        if (res == AAUDIO_ERROR_UNIMPLEMENTED) {
          res = api->streamRequestStop(ctx->stream);
        }
        if (res == AAUDIO_OK) {
          atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_PAUSED,
                                memory_order_release);
          rc = 0;
        } else {
          rc = (int32_t)res;
        }
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_in_release(ctx);
  return rc;
}

int32_t jni_aaudio_input_stop(void *handle) {
  const jni_aaudio_in_api_t *api = ensure_aaudio_in();
  jni_aaudio_input_ctx_t *ctx;
  int32_t rc = -1;
  if (api == NULL) {
    return -1;
  }
  ctx = aaudio_in_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL &&
        atomic_load_explicit(&ctx->state, memory_order_acquire) !=
            JNI_AAUDIO_IN_STATE_CLOSED) {
      aaudio_result_t res = api->streamRequestStop(ctx->stream);
      if (res == AAUDIO_OK) {
        atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_OPEN,
                              memory_order_release);
        rc = 0;
      } else {
        rc = (int32_t)res;
      }
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_in_release(ctx);
  return rc;
}

void jni_aaudio_input_close(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  jni_aaudio_input_ctx_t *ctx;
  if (o == NULL || o->ctx == NULL) {
    return;
  }
  ctx = o->ctx;
  o->ctx = NULL;
  atomic_store_explicit(&ctx->state, JNI_AAUDIO_IN_STATE_CLOSED,
                        memory_order_release);
  {
    JNI_GIL_RELEASE_SCOPE;
    aaudio_input_dispose_ctx(ctx);
  }
}

int32_t jni_aaudio_input_is_closed(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  if (o == NULL || o->ctx == NULL) {
    return 1;
  }
  return atomic_load_explicit(&o->ctx->state, memory_order_acquire) ==
                 JNI_AAUDIO_IN_STATE_CLOSED
             ? 1
             : 0;
}

int32_t jni_aaudio_input_state(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  if (o == NULL || o->ctx == NULL) {
    return JNI_AAUDIO_IN_STATE_CLOSED;
  }
  return atomic_load_explicit(&o->ctx->state, memory_order_acquire);
}

int32_t jni_aaudio_input_sample_rate(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->sample_rate : -1;
}

int32_t jni_aaudio_input_channels(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->channels : -1;
}

int32_t jni_aaudio_input_frames_per_burst(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? o->ctx->frames_per_burst : -1;
}

int32_t jni_aaudio_input_ring_capacity(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  return (o != NULL && o->ctx != NULL) ? (int32_t)o->ctx->ring.capacity_frames
                                       : -1;
}

int32_t jni_aaudio_input_available_read_frames(void *handle) {
  jni_aaudio_input_obj_t *o = (jni_aaudio_input_obj_t *)handle;
  return (o != NULL && o->ctx != NULL)
             ? (int32_t)cap_ring_available_read(&o->ctx->ring)
             : 0;
}

int32_t jni_aaudio_input_overrun_count(void *handle) {
  const jni_aaudio_in_api_t *api = ensure_aaudio_in();
  jni_aaudio_input_ctx_t *ctx = aaudio_in_retain_from_handle(handle);
  uint64_t total;
  int32_t xruns = 0;
  if (ctx == NULL) {
    return 0;
  }
  total = (uint64_t)atomic_load_explicit(&ctx->ring.overrun_callbacks,
                                         memory_order_relaxed);
  if (api != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&ctx->ctrl_mu);
    if (ctx->stream != NULL) {
      xruns = api->streamGetXRunCount(ctx->stream);
    }
    pthread_mutex_unlock(&ctx->ctrl_mu);
  }
  aaudio_in_release(ctx);
  if (xruns > 0) {
    total += (uint64_t)xruns;
  }
  return total > (uint64_t)INT32_MAX ? INT32_MAX : (int32_t)total;
}

int32_t jni_aaudio_input_read_f32(void *handle, float *dst,
                                  int32_t frame_offset, int32_t frame_count) {
  jni_aaudio_input_ctx_t *ctx;
  int32_t total_floats;
  int64_t start_float;
  int64_t need_floats;
  int32_t nread;
  if (dst == NULL || frame_offset < 0 || frame_count < 0) {
    return -1;
  }
  ctx = aaudio_in_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  if (frame_count == 0) {
    aaudio_in_release(ctx);
    return 0;
  }
  total_floats = (int32_t)Moonbit_array_length(dst);
  start_float = (int64_t)frame_offset * (int64_t)ctx->channels;
  need_floats = (int64_t)frame_count * (int64_t)ctx->channels;
  if (start_float > (int64_t)total_floats ||
      need_floats > (int64_t)total_floats - start_float) {
    aaudio_in_release(ctx);
    return -1;
  }
  nread = cap_ring_read_raw(&ctx->ring, dst + start_float, frame_count);
  aaudio_in_release(ctx);
  return nread;
}

int32_t jni_aaudio_input_read_f32_bytes(void *handle, uint8_t *dst,
                                        int32_t byte_offset,
                                        int32_t frame_count) {
  jni_aaudio_input_ctx_t *ctx;
  int32_t total_bytes;
  int64_t need_bytes;
  int32_t nread;
  if (dst == NULL || byte_offset < 0 || frame_count < 0) {
    return -1;
  }
  ctx = aaudio_in_retain_from_handle(handle);
  if (ctx == NULL) {
    return -1;
  }
  if (frame_count == 0) {
    aaudio_in_release(ctx);
    return 0;
  }
  total_bytes = (int32_t)Moonbit_array_length(dst);
  need_bytes = (int64_t)frame_count * (int64_t)ctx->channels * 4LL;
  if ((int64_t)byte_offset > (int64_t)total_bytes ||
      need_bytes > (int64_t)total_bytes - (int64_t)byte_offset) {
    aaudio_in_release(ctx);
    return -1;
  }
  nread = cap_ring_read_raw(&ctx->ring, dst + byte_offset, frame_count);
  aaudio_in_release(ctx);
  return nread;
}

#else

static void aaudio_in_host_noop_finalize(void *p) { (void)p; }

int32_t jni_aaudio_input_supported(void) { return 0; }

void *jni_aaudio_input_open(int32_t sample_rate, int32_t channels,
                            int32_t ring_capacity_frames, int32_t low_latency,
                            int32_t input_preset) {
  void **o = (void **)moonbit_make_external_object(aaudio_in_host_noop_finalize,
                                                   sizeof(void *));
  (void)sample_rate;
  (void)channels;
  (void)ring_capacity_frames;
  (void)low_latency;
  (void)input_preset;
  *o = NULL;
  return o;
}

int32_t jni_aaudio_input_start(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_pause(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_stop(void *handle) {
  (void)handle;
  return -1;
}

void jni_aaudio_input_close(void *handle) { (void)handle; }

int32_t jni_aaudio_input_is_closed(void *handle) {
  (void)handle;
  return 1;
}

int32_t jni_aaudio_input_state(void *handle) {
  (void)handle;
  return JNI_AAUDIO_IN_STATE_CLOSED;
}

int32_t jni_aaudio_input_sample_rate(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_channels(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_frames_per_burst(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_ring_capacity(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_aaudio_input_available_read_frames(void *handle) {
  (void)handle;
  return 0;
}

int32_t jni_aaudio_input_overrun_count(void *handle) {
  (void)handle;
  return 0;
}

int32_t jni_aaudio_input_read_f32(void *handle, float *dst,
                                  int32_t frame_offset, int32_t frame_count) {
  (void)handle;
  (void)dst;
  (void)frame_offset;
  (void)frame_count;
  return -1;
}

int32_t jni_aaudio_input_read_f32_bytes(void *handle, uint8_t *dst,
                                        int32_t byte_offset,
                                        int32_t frame_count) {
  (void)handle;
  (void)dst;
  (void)byte_offset;
  (void)frame_count;
  return -1;
}

#endif

typedef struct {
  jni_capture_ring_t ring;
  int32_t iters;
} jni_aaudio_in_tsan_ctx_t;

static void *aaudio_in_tsan_producer(void *arg) {
  jni_aaudio_in_tsan_ctx_t *ctx = (jni_aaudio_in_tsan_ctx_t *)arg;
  float chunk[64];
  int32_t i;
  for (i = 0; i < 64; i++) {
    chunk[i] = (float)i * 0.01f;
  }
  for (i = 0; i < ctx->iters; i++) {
    (void)cap_ring_write_f32(&ctx->ring, chunk, 32);
  }
  return NULL;
}

int32_t jni_test_aaudio_input_ring_tsan(int32_t iters) {
  jni_aaudio_in_tsan_ctx_t ctx;
  pthread_t thr;
  float out[64];
  int32_t i;
  uint32_t total = 0;
  if (iters <= 0) {
    return 0;
  }
  memset(&ctx, 0, sizeof(ctx));
  if (cap_ring_init(&ctx.ring, 256, 1) != 0) {
    return 0;
  }
  ctx.iters = iters;
  if (pthread_create(&thr, NULL, aaudio_in_tsan_producer, &ctx) != 0) {
    cap_ring_destroy(&ctx.ring);
    return 0;
  }
  for (i = 0; i < iters * 2; i++) {
    total += cap_ring_read_raw(&ctx.ring, out, 32);
    (void)cap_ring_available_read(&ctx.ring);
    (void)atomic_load_explicit(&ctx.ring.overrun_callbacks,
                               memory_order_acquire);
  }
  pthread_join(thr, NULL);
  total += cap_ring_read_raw(&ctx.ring, out, 64);
  cap_ring_destroy(&ctx.ring);
  return total > 0 ? 1 : 0;
}
