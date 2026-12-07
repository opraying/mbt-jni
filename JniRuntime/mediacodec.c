#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"
#include "jni_common.h"

#ifdef __ANDROID__

#include <android/native_window.h>
#include <dlfcn.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>
#include <pthread.h>

#include "runtime.h"

typedef AMediaCodec *(*fn_mc_create_decoder)(const char *);
typedef AMediaCodec *(*fn_mc_create_encoder)(const char *);
typedef media_status_t (*fn_mc_delete)(AMediaCodec *);
typedef media_status_t (*fn_mc_configure)(AMediaCodec *, const AMediaFormat *,
                                          ANativeWindow *, AMediaCrypto *,
                                          uint32_t);
typedef media_status_t (*fn_mc_start)(AMediaCodec *);
typedef media_status_t (*fn_mc_stop)(AMediaCodec *);
typedef media_status_t (*fn_mc_flush)(AMediaCodec *);
typedef uint8_t *(*fn_mc_get_input_buf)(AMediaCodec *, size_t, size_t *);
typedef uint8_t *(*fn_mc_get_output_buf)(AMediaCodec *, size_t, size_t *);
typedef ssize_t (*fn_mc_dequeue_input)(AMediaCodec *, int64_t);
typedef media_status_t (*fn_mc_queue_input)(AMediaCodec *, size_t, off_t,
                                            size_t, uint64_t, uint32_t);
typedef ssize_t (*fn_mc_dequeue_output)(AMediaCodec *, AMediaCodecBufferInfo *,
                                        int64_t);
typedef media_status_t (*fn_mc_release_output)(AMediaCodec *, size_t, bool);
typedef AMediaFormat *(*fn_mc_get_output_fmt)(AMediaCodec *);
typedef AMediaFormat *(*fn_mf_new)(void);
typedef media_status_t (*fn_mf_delete)(AMediaFormat *);
typedef void (*fn_mf_set_string)(AMediaFormat *, const char *, const char *);
typedef void (*fn_mf_set_int32)(AMediaFormat *, const char *, int32_t);
typedef bool (*fn_mf_get_int32)(AMediaFormat *, const char *, int32_t *);

typedef struct {
  int tried;
  int ok;
  void *lib;
  fn_mc_create_decoder create_decoder;
  fn_mc_create_encoder create_encoder;
  fn_mc_delete del;
  fn_mc_configure configure;
  fn_mc_start start;
  fn_mc_stop stop;
  fn_mc_flush flush;
  fn_mc_get_input_buf get_input_buf;
  fn_mc_get_output_buf get_output_buf;
  fn_mc_dequeue_input dequeue_input;
  fn_mc_queue_input queue_input;
  fn_mc_dequeue_output dequeue_output;
  fn_mc_release_output release_output;
  fn_mc_get_output_fmt get_output_fmt;
  fn_mf_new mf_new;
  fn_mf_delete mf_delete;
  fn_mf_set_string mf_set_string;
  fn_mf_set_int32 mf_set_int32;
  fn_mf_get_int32 mf_get_int32;
} jni_mc_api_t;

static pthread_mutex_t g_mc_mu = PTHREAD_MUTEX_INITIALIZER;
static jni_mc_api_t g_mc = {0};

static int ensure_mc_api(void) {
  int ok;
  pthread_mutex_lock(&g_mc_mu);
  if (!g_mc.tried) {
    g_mc.tried = 1;
    void *lib = dlopen("libmediandk.so", RTLD_NOW | RTLD_LOCAL);
    if (lib != NULL) {
      g_mc.lib = lib;
      g_mc.create_decoder =
          (fn_mc_create_decoder)dlsym(lib, "AMediaCodec_createDecoderByType");
      g_mc.create_encoder =
          (fn_mc_create_encoder)dlsym(lib, "AMediaCodec_createEncoderByType");
      g_mc.del = (fn_mc_delete)dlsym(lib, "AMediaCodec_delete");
      g_mc.configure = (fn_mc_configure)dlsym(lib, "AMediaCodec_configure");
      g_mc.start = (fn_mc_start)dlsym(lib, "AMediaCodec_start");
      g_mc.stop = (fn_mc_stop)dlsym(lib, "AMediaCodec_stop");
      g_mc.flush = (fn_mc_flush)dlsym(lib, "AMediaCodec_flush");
      g_mc.get_input_buf =
          (fn_mc_get_input_buf)dlsym(lib, "AMediaCodec_getInputBuffer");
      g_mc.get_output_buf =
          (fn_mc_get_output_buf)dlsym(lib, "AMediaCodec_getOutputBuffer");
      g_mc.dequeue_input =
          (fn_mc_dequeue_input)dlsym(lib, "AMediaCodec_dequeueInputBuffer");
      g_mc.queue_input =
          (fn_mc_queue_input)dlsym(lib, "AMediaCodec_queueInputBuffer");
      g_mc.dequeue_output =
          (fn_mc_dequeue_output)dlsym(lib, "AMediaCodec_dequeueOutputBuffer");
      g_mc.release_output =
          (fn_mc_release_output)dlsym(lib, "AMediaCodec_releaseOutputBuffer");
      g_mc.get_output_fmt =
          (fn_mc_get_output_fmt)dlsym(lib, "AMediaCodec_getOutputFormat");
      g_mc.mf_new = (fn_mf_new)dlsym(lib, "AMediaFormat_new");
      g_mc.mf_delete = (fn_mf_delete)dlsym(lib, "AMediaFormat_delete");
      g_mc.mf_set_string =
          (fn_mf_set_string)dlsym(lib, "AMediaFormat_setString");
      g_mc.mf_set_int32 = (fn_mf_set_int32)dlsym(lib, "AMediaFormat_setInt32");
      g_mc.mf_get_int32 = (fn_mf_get_int32)dlsym(lib, "AMediaFormat_getInt32");
      g_mc.ok = (g_mc.create_decoder != NULL && g_mc.create_encoder != NULL &&
                 g_mc.del != NULL && g_mc.configure != NULL &&
                 g_mc.start != NULL && g_mc.stop != NULL &&
                 g_mc.flush != NULL && g_mc.get_input_buf != NULL &&
                 g_mc.get_output_buf != NULL && g_mc.dequeue_input != NULL &&
                 g_mc.queue_input != NULL && g_mc.dequeue_output != NULL &&
                 g_mc.release_output != NULL && g_mc.get_output_fmt != NULL &&
                 g_mc.mf_new != NULL && g_mc.mf_delete != NULL &&
                 g_mc.mf_set_string != NULL && g_mc.mf_set_int32 != NULL &&
                 g_mc.mf_get_int32 != NULL);
    }
  }
  ok = g_mc.ok;
  pthread_mutex_unlock(&g_mc_mu);
  return ok;
}

typedef struct {
  _Atomic int32_t refs;
  pthread_mutex_t ctrl_mu;
  AMediaCodec *codec;
  int32_t started;
  _Atomic int32_t closed;
} jni_mc_inner_t;

typedef struct {
  jni_mc_inner_t *inner;
} jni_mc_handle_t;

static int mc_inner_try_retain(jni_mc_inner_t *in) {
  int32_t cur;
  if (in == NULL) {
    return 0;
  }
  cur = atomic_load_explicit(&in->refs, memory_order_relaxed);
  while (cur > 0) {
    if (atomic_compare_exchange_weak_explicit(
            &in->refs, &cur, cur + 1, memory_order_acq_rel,
            memory_order_relaxed)) {
      return 1;
    }
  }
  return 0;
}

static void mc_inner_release(jni_mc_inner_t *in) {
  if (in == NULL) {
    return;
  }
  if (atomic_fetch_sub_explicit(&in->refs, 1, memory_order_acq_rel) == 1) {
    pthread_mutex_destroy(&in->ctrl_mu);
    free(in);
  }
}

static jni_mc_inner_t *mc_retain_from_handle(void *handle) {
  jni_mc_handle_t *h = (jni_mc_handle_t *)handle;
  jni_mc_inner_t *in;
  if (h == NULL || h->inner == NULL) {
    return NULL;
  }
  in = h->inner;
  if (atomic_load_explicit(&in->closed, memory_order_acquire) != 0) {
    return NULL;
  }
  if (!mc_inner_try_retain(in)) {
    return NULL;
  }
  return in;
}

static void mc_dispose_inner(void *arg) {
  jni_mc_inner_t *in = (jni_mc_inner_t *)arg;
  if (in == NULL) {
    return;
  }
  pthread_mutex_lock(&in->ctrl_mu);
  atomic_store_explicit(&in->closed, 1, memory_order_release);
  if (in->codec != NULL && ensure_mc_api()) {
    AMediaCodec *c = in->codec;
    int32_t was_started = in->started;
    in->codec = NULL;
    in->started = 0;
    if (was_started) {
      g_mc.stop(c);
    }
    g_mc.del(c);
  } else {
    in->codec = NULL;
    in->started = 0;
  }
  pthread_mutex_unlock(&in->ctrl_mu);
  mc_inner_release(in);
}

static void mc_handle_finalize(void *self) {
  jni_mc_handle_t *h = (jni_mc_handle_t *)self;
  if (h != NULL && h->inner != NULL) {
    jni_mc_inner_t *in = h->inner;
    h->inner = NULL;
    atomic_store_explicit(&in->closed, 1, memory_order_release);
    /* Never release the GIL or block on AMediaCodec_stop/delete in a finalizer. */
    jni_async_dispose_enqueue(mc_dispose_inner, in);
  }
}

int32_t jni_mediacodec_supported(void) { return ensure_mc_api() ? 1 : 0; }

void *jni_mediacodec_create(moonbit_bytes_t mime, int32_t is_encoder) {
  char mime_s[128];
  char *mime_h = NULL;
  const char *mime_p = NULL;
  AMediaCodec *c = NULL;
  jni_mc_inner_t *in = NULL;
  jni_mc_handle_t *h = (jni_mc_handle_t *)moonbit_make_external_object(
      mc_handle_finalize, sizeof(jni_mc_handle_t));
  h->inner = NULL;
  if (!ensure_mc_api() ||
      !jni_bytes_to_cstr(mime, mime_s, sizeof(mime_s), &mime_h, &mime_p)) {
    jni_cstr_free(mime_h);
    return h;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    c = is_encoder ? g_mc.create_encoder(mime_p) : g_mc.create_decoder(mime_p);
  }
  jni_cstr_free(mime_h);
  if (c == NULL) {
    return h;
  }
  in = (jni_mc_inner_t *)calloc(1, sizeof(jni_mc_inner_t));
  if (in == NULL) {
    JNI_GIL_RELEASE_SCOPE;
    g_mc.del(c);
    return h;
  }
  atomic_init(&in->refs, 1);
  pthread_mutex_init(&in->ctrl_mu, NULL);
  in->codec = c;
  in->started = 0;
  atomic_init(&in->closed, 0);
  h->inner = in;
  return h;
}

int32_t jni_mediacodec_configure_video(
    void *handle, moonbit_bytes_t mime, int32_t width, int32_t height,
    uint64_t surface_window_ptr, int32_t bitrate, int32_t frame_rate,
    int32_t i_frame_interval, int32_t color_format, int32_t is_encoder) {
  char mime_s[128];
  char *mime_h = NULL;
  const char *mime_p = NULL;
  jni_mc_inner_t *in;
  int32_t rc = -1;
  if (width <= 0 || height <= 0 || !ensure_mc_api()) {
    return -1;
  }
  if (!jni_bytes_to_cstr(mime, mime_s, sizeof(mime_s), &mime_h, &mime_p)) {
    jni_cstr_free(mime_h);
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    jni_cstr_free(mime_h);
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      AMediaFormat *fmt = g_mc.mf_new();
      if (fmt != NULL) {
        ANativeWindow *win = (ANativeWindow *)(uintptr_t)surface_window_ptr;
        uint32_t flags = is_encoder ? AMEDIACODEC_CONFIGURE_FLAG_ENCODE : 0U;
        media_status_t st;
        g_mc.mf_set_string(fmt, "mime", mime_p);
        g_mc.mf_set_int32(fmt, "width", width);
        g_mc.mf_set_int32(fmt, "height", height);
        if (bitrate > 0) {
          g_mc.mf_set_int32(fmt, "bitrate", bitrate);
        }
        if (frame_rate > 0) {
          g_mc.mf_set_int32(fmt, "frame-rate", frame_rate);
        }
        if (i_frame_interval > 0) {
          g_mc.mf_set_int32(fmt, "i-frame-interval", i_frame_interval);
        }
        if (color_format > 0) {
          g_mc.mf_set_int32(fmt, "color-format", color_format);
        }
        st = g_mc.configure(in->codec, fmt, win, NULL, flags);
        g_mc.mf_delete(fmt);
        rc = (st == AMEDIA_OK) ? 0 : (int32_t)st;
      }
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  jni_cstr_free(mime_h);
  return rc;
}

int32_t jni_mediacodec_start(void *handle) {
  jni_mc_inner_t *in;
  int32_t rc = -1;
  if (!ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      media_status_t st = g_mc.start(in->codec);
      if (st == AMEDIA_OK) {
        in->started = 1;
        rc = 0;
      } else {
        rc = (int32_t)st;
      }
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  return rc;
}

int32_t jni_mediacodec_stop(void *handle) {
  jni_mc_inner_t *in;
  int32_t rc = -1;
  if (!ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      media_status_t st = g_mc.stop(in->codec);
      in->started = 0;
      rc = (st == AMEDIA_OK) ? 0 : (int32_t)st;
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  return rc;
}

int32_t jni_mediacodec_flush(void *handle) {
  jni_mc_inner_t *in;
  int32_t rc = -1;
  if (!ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      media_status_t st = g_mc.flush(in->codec);
      rc = (st == AMEDIA_OK) ? 0 : (int32_t)st;
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  return rc;
}

void jni_mediacodec_close(void *handle) {
  jni_mc_handle_t *h = (jni_mc_handle_t *)handle;
  jni_mc_inner_t *in;
  if (h == NULL || h->inner == NULL) {
    return;
  }
  in = h->inner;
  h->inner = NULL;
  atomic_store_explicit(&in->closed, 1, memory_order_release);
  {
    JNI_GIL_RELEASE_SCOPE;
    mc_dispose_inner(in);
  }
}

int32_t jni_mediacodec_is_closed(void *handle) {
  jni_mc_handle_t *h = (jni_mc_handle_t *)handle;
  if (h == NULL || h->inner == NULL) {
    return 1;
  }
  return atomic_load_explicit(&h->inner->closed, memory_order_acquire) != 0 ? 1
                                                                            : 0;
}

int32_t jni_mediacodec_dequeue_input(void *handle, int64_t timeout_us) {
  jni_mc_inner_t *in;
  ssize_t idx = -1;
  if (!ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      idx = g_mc.dequeue_input(in->codec, timeout_us);
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  return (int32_t)idx;
}

int32_t jni_mediacodec_queue_input(void *handle, int32_t index,
                                   moonbit_bytes_t src, int32_t src_offset,
                                   int32_t src_len, int64_t pts_us,
                                   int32_t flags) {
  jni_mc_inner_t *in;
  uint8_t stack_buf[4096];
  uint8_t *staged = NULL;
  uint8_t *heap_buf = NULL;
  int32_t rc = -1;
  if (index < 0 || src_offset < 0 || src_len < 0 || !ensure_mc_api()) {
    return -1;
  }
  if (src_len > 0) {
    int32_t total;
    if (src == NULL) {
      return -1;
    }
    total = (int32_t)Moonbit_array_length(src);
    if (src_offset > total || src_len > total - src_offset) {
      return -1;
    }
    if ((size_t)src_len <= sizeof(stack_buf)) {
      staged = stack_buf;
    } else {
      heap_buf = (uint8_t *)malloc((size_t)src_len);
      if (heap_buf == NULL) {
        return -1;
      }
      staged = heap_buf;
    }
    memcpy(staged, (const uint8_t *)src + src_offset, (size_t)src_len);
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    free(heap_buf);
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      size_t buf_cap = 0;
      uint8_t *dst = g_mc.get_input_buf(in->codec, (size_t)index, &buf_cap);
      if (dst != NULL && (size_t)src_len <= buf_cap) {
        media_status_t st;
        if (src_len > 0) {
          memcpy(dst, staged, (size_t)src_len);
        }
        st = g_mc.queue_input(in->codec, (size_t)index, 0, (size_t)src_len,
                              pts_us >= 0 ? (uint64_t)pts_us : 0ULL,
                              (uint32_t)flags);
        rc = (st == AMEDIA_OK) ? 0 : (int32_t)st;
      }
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  free(heap_buf);
  return rc;
}

int32_t jni_mediacodec_dequeue_output(void *handle, int64_t timeout_us,
                                      int32_t *out_info, int64_t *out_pts) {
  jni_mc_inner_t *in;
  AMediaCodecBufferInfo info;
  ssize_t status = -100;
  if (out_info == NULL || out_pts == NULL ||
      (int32_t)Moonbit_array_length(out_info) < 4 ||
      (int32_t)Moonbit_array_length(out_pts) < 1 || !ensure_mc_api()) {
    return -100;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -100;
  }
  memset(&info, 0, sizeof(info));
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      status = g_mc.dequeue_output(in->codec, &info, timeout_us);
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  if (status >= 0) {
    out_info[0] = (int32_t)status;
    out_info[1] = info.offset;
    out_info[2] = info.size;
    out_info[3] = (int32_t)info.flags;
    out_pts[0] = info.presentationTimeUs;
    return 0;
  }
  if (status == AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
    return -1;
  }
  if (status == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
    return -2;
  }
  if (status == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
    return -3;
  }
  return -100;
}

int32_t jni_mediacodec_read_output(void *handle, int32_t index, uint8_t *dst,
                                   int32_t dst_offset, int32_t max_len) {
  jni_mc_inner_t *in;
  int32_t dst_total;
  int32_t avail_dst;
  int32_t limit;
  uint8_t stack_buf[4096];
  uint8_t *staged = NULL;
  uint8_t *heap_buf = NULL;
  int32_t to_copy = -1;
  if (index < 0 || dst == NULL || dst_offset < 0 || max_len < 0 ||
      !ensure_mc_api()) {
    return -1;
  }
  dst_total = (int32_t)Moonbit_array_length(dst);
  if (dst_offset > dst_total) {
    return -1;
  }
  avail_dst = dst_total - dst_offset;
  limit = max_len < avail_dst ? max_len : avail_dst;
  if (limit > 0) {
    if ((size_t)limit <= sizeof(stack_buf)) {
      staged = stack_buf;
    } else {
      heap_buf = (uint8_t *)malloc((size_t)limit);
      if (heap_buf == NULL) {
        return -1;
      }
      staged = heap_buf;
    }
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    free(heap_buf);
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      size_t out_cap = 0;
      uint8_t *src = g_mc.get_output_buf(in->codec, (size_t)index, &out_cap);
      if (src != NULL) {
        to_copy = (size_t)limit < out_cap ? limit : (int32_t)out_cap;
        if (to_copy > 0) {
          memcpy(staged, src, (size_t)to_copy);
        }
      }
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  if (to_copy > 0) {
    memcpy(dst + dst_offset, staged, (size_t)to_copy);
  }
  free(heap_buf);
  return to_copy;
}

int32_t jni_mediacodec_release_output(void *handle, int32_t index,
                                      int32_t render) {
  jni_mc_inner_t *in;
  int32_t rc = -1;
  if (index < 0 || !ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      media_status_t st =
          g_mc.release_output(in->codec, (size_t)index, render != 0);
      rc = (st == AMEDIA_OK) ? 0 : (int32_t)st;
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  return rc;
}

int32_t jni_mediacodec_output_format(void *handle, int32_t *out_fmt) {
  jni_mc_inner_t *in;
  int32_t w = 0, ht = 0, stride = 0, slice_h = 0, color_fmt = 0;
  int ok = 0;
  if (out_fmt == NULL || (int32_t)Moonbit_array_length(out_fmt) < 5 ||
      !ensure_mc_api()) {
    return -1;
  }
  in = mc_retain_from_handle(handle);
  if (in == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&in->ctrl_mu);
    if (atomic_load_explicit(&in->closed, memory_order_acquire) == 0 &&
        in->codec != NULL) {
      AMediaFormat *fmt = g_mc.get_output_fmt(in->codec);
      if (fmt != NULL) {
        g_mc.mf_get_int32(fmt, "width", &w);
        g_mc.mf_get_int32(fmt, "height", &ht);
        g_mc.mf_get_int32(fmt, "stride", &stride);
        g_mc.mf_get_int32(fmt, "slice-height", &slice_h);
        g_mc.mf_get_int32(fmt, "color-format", &color_fmt);
        g_mc.mf_delete(fmt);
        ok = 1;
      }
    }
    pthread_mutex_unlock(&in->ctrl_mu);
  }
  mc_inner_release(in);
  if (!ok) {
    return -1;
  }
  out_fmt[0] = w;
  out_fmt[1] = ht;
  out_fmt[2] = stride;
  out_fmt[3] = slice_h;
  out_fmt[4] = color_fmt;
  return 0;
}

#else /* Non-Android host stubs */

static void mc_host_noop_finalize(void *p) { (void)p; }

static void *mc_host_empty_handle(void) {
  void **p = (void **)moonbit_make_external_object(mc_host_noop_finalize,
                                                   sizeof(void *));
  *p = NULL;
  return p;
}

int32_t jni_mediacodec_supported(void) { return 0; }

void *jni_mediacodec_create(moonbit_bytes_t mime, int32_t is_encoder) {
  (void)mime;
  (void)is_encoder;
  return mc_host_empty_handle();
}

int32_t jni_mediacodec_configure_video(
    void *handle, moonbit_bytes_t mime, int32_t width, int32_t height,
    uint64_t surface_window_ptr, int32_t bitrate, int32_t frame_rate,
    int32_t i_frame_interval, int32_t color_format, int32_t is_encoder) {
  (void)handle;
  (void)mime;
  (void)width;
  (void)height;
  (void)surface_window_ptr;
  (void)bitrate;
  (void)frame_rate;
  (void)i_frame_interval;
  (void)color_format;
  (void)is_encoder;
  return -1;
}

int32_t jni_mediacodec_start(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_mediacodec_stop(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_mediacodec_flush(void *handle) {
  (void)handle;
  return -1;
}

void jni_mediacodec_close(void *handle) { (void)handle; }

int32_t jni_mediacodec_is_closed(void *handle) {
  (void)handle;
  return 1;
}

int32_t jni_mediacodec_dequeue_input(void *handle, int64_t timeout_us) {
  (void)handle;
  (void)timeout_us;
  return -1;
}

int32_t jni_mediacodec_queue_input(void *handle, int32_t index,
                                   moonbit_bytes_t src, int32_t src_offset,
                                   int32_t src_len, int64_t pts_us,
                                   int32_t flags) {
  (void)handle;
  (void)index;
  (void)src;
  (void)src_offset;
  (void)src_len;
  (void)pts_us;
  (void)flags;
  return -1;
}

int32_t jni_mediacodec_dequeue_output(void *handle, int64_t timeout_us,
                                      int32_t *out_info, int64_t *out_pts) {
  (void)handle;
  (void)timeout_us;
  (void)out_info;
  (void)out_pts;
  return -100;
}

int32_t jni_mediacodec_read_output(void *handle, int32_t index, uint8_t *dst,
                                   int32_t dst_offset, int32_t max_len) {
  (void)handle;
  (void)index;
  (void)dst;
  (void)dst_offset;
  (void)max_len;
  return -1;
}

int32_t jni_mediacodec_release_output(void *handle, int32_t index,
                                      int32_t render) {
  (void)handle;
  (void)index;
  (void)render;
  return -1;
}

int32_t jni_mediacodec_output_format(void *handle, int32_t *out_fmt) {
  (void)handle;
  (void)out_fmt;
  return -1;
}

#endif
