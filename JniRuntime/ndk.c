#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"
#include "jni_common.h"

typedef void (*jni_vsync_fn)(void *box, int64_t frame_time_ns);
typedef int32_t (*jni_looper_fd_fn)(void *box, int32_t fd, int32_t events);

#ifdef __ANDROID__

#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/bitmap.h>
#include <android/choreographer.h>
#include <android/hardware_buffer.h>
#include <android/hardware_buffer_jni.h>
#include <android/looper.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <android/sensor.h>
#include <android/sharedmem.h>

#include "runtime.h"

extern uint64_t jni_object_peer(void *external);

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

int32_t jni_ndk_supported(void) { return 1; }

uint64_t jni_ndk_asset_manager_from_java(void *asset_manager) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject obj;
  AAssetManager *mgr = NULL;
  if (env == NULL || asset_manager == NULL) {
    return 0;
  }
  obj = peer(asset_manager);
  if (obj == NULL) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = AAssetManager_fromJava(env, obj);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return 0;
  }
  return (uint64_t)(uintptr_t)mgr;
}

int32_t jni_ndk_asset_open_fd(void *asset_manager, moonbit_bytes_t path,
                              int64_t *out_meta) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject mgr_obj;
  AAssetManager *mgr;
  AAsset *asset;
  char path_s[256];
  char *path_h = NULL;
  const char *path_p = NULL;
  off64_t start = 0;
  off64_t len = 0;
  int fd = -1;
  if (env == NULL || asset_manager == NULL || path == NULL || out_meta == NULL ||
      (int32_t)Moonbit_array_length(out_meta) < 2) {
    return -1;
  }
  mgr_obj = peer(asset_manager);
  if (mgr_obj == NULL) {
    return -1;
  }
  if (!jni_bytes_to_cstr(path, path_s, sizeof(path_s), &path_h, &path_p)) {
    jni_cstr_free(path_h);
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = AAssetManager_fromJava(env, mgr_obj);
    if (mgr != NULL) {
      asset = AAssetManager_open(mgr, path_p, AASSET_MODE_UNKNOWN);
      if (asset != NULL) {
        fd = AAsset_openFileDescriptor64(asset, &start, &len);
        AAsset_close(asset);
      }
    }
  }
  jni_cstr_free(path_h);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    if (fd >= 0) {
      close(fd);
    }
    return -1;
  }
  if (fd < 0) {
    return -1;
  }
  out_meta[0] = (int64_t)start;
  out_meta[1] = (int64_t)len;
  return (int32_t)fd;
}

moonbit_bytes_t jni_ndk_asset_read_bytes(void *asset_manager,
                                         moonbit_bytes_t path,
                                         int32_t *out_ok) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject mgr_obj;
  AAssetManager *mgr;
  AAsset *asset = NULL;
  char path_s[256];
  char *path_h = NULL;
  const char *path_p = NULL;
  const void *buf = NULL;
  off64_t len = 0;
  moonbit_bytes_t out;
  if (out_ok != NULL && (int32_t)Moonbit_array_length(out_ok) >= 1) {
    out_ok[0] = 0;
  }
  if (env == NULL || asset_manager == NULL || path == NULL || out_ok == NULL ||
      (int32_t)Moonbit_array_length(out_ok) < 1) {
    return moonbit_make_bytes(0, 0);
  }
  mgr_obj = peer(asset_manager);
  if (mgr_obj == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  if (!jni_bytes_to_cstr(path, path_s, sizeof(path_s), &path_h, &path_p)) {
    jni_cstr_free(path_h);
    return moonbit_make_bytes(0, 0);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = AAssetManager_fromJava(env, mgr_obj);
    if (mgr != NULL) {
      asset = AAssetManager_open(mgr, path_p, AASSET_MODE_BUFFER);
      if (asset != NULL) {
        len = AAsset_getLength64(asset);
        if (len > 0 && len <= (off64_t)INT32_MAX) {
          buf = AAsset_getBuffer(asset);
        }
      }
    }
  }
  jni_cstr_free(path_h);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    if (asset != NULL) {
      JNI_GIL_RELEASE_SCOPE;
      AAsset_close(asset);
    }
    return moonbit_make_bytes(0, 0);
  }
  if (asset == NULL || len < 0 || len > (off64_t)INT32_MAX ||
      (len > 0 && buf == NULL)) {
    if (asset != NULL) {
      JNI_GIL_RELEASE_SCOPE;
      AAsset_close(asset);
    }
    return moonbit_make_bytes(0, 0);
  }
  out = moonbit_make_bytes((int32_t)len, 0);
  if (out == NULL) {
    {
      JNI_GIL_RELEASE_SCOPE;
      AAsset_close(asset);
    }
    return moonbit_make_bytes(0, 0);
  }
  if (len > 0) {
    memcpy(out, buf, (size_t)len);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    AAsset_close(asset);
  }
  out_ok[0] = 1;
  return out;
}

uint64_t jni_ndk_native_window_from_surface(void *surface) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject obj;
  ANativeWindow *win = NULL;
  if (env == NULL || surface == NULL) {
    return 0;
  }
  obj = peer(surface);
  if (obj == NULL) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    win = ANativeWindow_fromSurface(env, obj);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    if (win != NULL) {
      JNI_GIL_RELEASE_SCOPE;
      ANativeWindow_release(win);
    }
    return 0;
  }
  return (uint64_t)(uintptr_t)win;
}

int32_t jni_ndk_native_window_width(uint64_t window_ptr) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  int32_t v;
  if (win == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getWidth(win);
  }
  return v;
}

int32_t jni_ndk_native_window_height(uint64_t window_ptr) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  int32_t v;
  if (win == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getHeight(win);
  }
  return v;
}

int32_t jni_ndk_native_window_format(uint64_t window_ptr) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  int32_t v;
  if (win == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getFormat(win);
  }
  return v;
}

int32_t jni_ndk_native_window_set_buffers_geometry(uint64_t window_ptr,
                                                   int32_t width,
                                                   int32_t height,
                                                   int32_t format) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  int32_t rc;
  if (win == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = ANativeWindow_setBuffersGeometry(win, width, height, format);
  }
  return rc;
}

void jni_ndk_native_window_release(uint64_t window_ptr) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  if (win == NULL) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    ANativeWindow_release(win);
  }
}

/* GC-managed ANativeWindow handle (async dispose on GC, acquire across GIL release). */
typedef struct {
  ANativeWindow *win;
} jni_nw_obj_t;

static void nw_dispose_async(void *arg) {
  ANativeWindow *win = (ANativeWindow *)arg;
  if (win != NULL) {
    ANativeWindow_release(win);
  }
}

static void nw_finalize(void *p) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)p;
  if (o != NULL && o->win != NULL) {
    ANativeWindow *win = o->win;
    o->win = NULL;
    jni_async_dispose_enqueue(nw_dispose_async, win);
  }
}

static void *make_nw_handle(ANativeWindow *win) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)moonbit_make_external_object(
      nw_finalize, sizeof(jni_nw_obj_t));
  o->win = win;
  return o;
}

void *jni_ndk_nw_from_surface(void *surface) {
  uint64_t ptr = jni_ndk_native_window_from_surface(surface);
  return make_nw_handle((ANativeWindow *)(uintptr_t)ptr);
}

int32_t jni_ndk_nw_width(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  ANativeWindow *win;
  int32_t v;
  if (o == NULL || o->win == NULL) {
    return -1;
  }
  win = o->win;
  ANativeWindow_acquire(win);
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getWidth(win);
    ANativeWindow_release(win);
  }
  return v;
}

int32_t jni_ndk_nw_height(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  ANativeWindow *win;
  int32_t v;
  if (o == NULL || o->win == NULL) {
    return -1;
  }
  win = o->win;
  ANativeWindow_acquire(win);
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getHeight(win);
    ANativeWindow_release(win);
  }
  return v;
}

int32_t jni_ndk_nw_format(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  ANativeWindow *win;
  int32_t v;
  if (o == NULL || o->win == NULL) {
    return -1;
  }
  win = o->win;
  ANativeWindow_acquire(win);
  {
    JNI_GIL_RELEASE_SCOPE;
    v = ANativeWindow_getFormat(win);
    ANativeWindow_release(win);
  }
  return v;
}

int32_t jni_ndk_nw_set_buffers_geometry(void *handle, int32_t width,
                                        int32_t height, int32_t format) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  ANativeWindow *win;
  int32_t rc;
  if (o == NULL || o->win == NULL) {
    return -1;
  }
  win = o->win;
  ANativeWindow_acquire(win);
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = ANativeWindow_setBuffersGeometry(win, width, height, format);
    ANativeWindow_release(win);
  }
  return rc;
}

uint64_t jni_ndk_nw_raw_ptr(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  if (o == NULL || o->win == NULL) {
    return 0ULL;
  }
  return (uint64_t)(uintptr_t)o->win;
}

void jni_ndk_nw_close(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  if (o != NULL && o->win != NULL) {
    ANativeWindow *win = o->win;
    o->win = NULL;
    JNI_GIL_RELEASE_SCOPE;
    ANativeWindow_release(win);
  }
}

int32_t jni_ndk_nw_is_closed(void *handle) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  return (o == NULL || o->win == NULL) ? 1 : 0;
}

int32_t jni_ndk_native_window_present_rgba(uint64_t window_ptr,
                                           moonbit_bytes_t src,
                                           int32_t src_offset, int32_t src_len,
                                           int32_t width, int32_t height,
                                           int32_t src_stride_bytes);

int32_t jni_ndk_nw_present_rgba(void *handle, moonbit_bytes_t src,
                                int32_t src_offset, int32_t src_len,
                                int32_t width, int32_t height,
                                int32_t src_stride_bytes) {
  jni_nw_obj_t *o = (jni_nw_obj_t *)handle;
  ANativeWindow *win;
  int32_t rc;
  if (o == NULL || o->win == NULL) {
    return -1;
  }
  win = o->win;
  ANativeWindow_acquire(win);
  rc = jni_ndk_native_window_present_rgba((uint64_t)(uintptr_t)win, src,
                                          src_offset, src_len, width, height,
                                          src_stride_bytes);
  {
    JNI_GIL_RELEASE_SCOPE;
    ANativeWindow_release(win);
  }
  return rc;
}

/* --------------------------------------------------------------------------
 * 1. AChoreographer VSync (API 24+ with dlsym upgrade to postFrameCallback64)
 * -------------------------------------------------------------------------- */

typedef void (*jni_choreo_post64_fn)(AChoreographer *,
                                     AChoreographer_frameCallback64, void *);

static jni_choreo_post64_fn g_choreo_post64 = NULL;
static pthread_once_t g_choreo_once = PTHREAD_ONCE_INIT;

static void init_choreo_api(void) {
  void *sym = dlsym(RTLD_DEFAULT, "AChoreographer_postFrameCallback64");
  if (sym != NULL) {
    memcpy(&g_choreo_post64, &sym, sizeof(g_choreo_post64));
  }
}

typedef struct {
  jni_vsync_fn invoke;
  void *box;
  int32_t gil_held; /* 0: MainOnly (posted from the main looper thread) */
} jni_vsync_ctx_t;

static void dispatch_vsync_ctx(jni_vsync_ctx_t *ctx, int64_t frame_time_ns) {
  jni_vsync_fn invoke;
  void *box;
  int32_t gil_held;
  if (ctx == NULL) {
    return;
  }
  invoke = ctx->invoke;
  box = ctx->box;
  gil_held = ctx->gil_held;
  free(ctx);
  if (!gil_held) {
    jni_main_only_check("Choreographer vsync");
  }
  {
    JNI_GIL_HOLD_SCOPE;
    if (invoke != NULL && box != NULL) {
      invoke(box, frame_time_ns);
    }
    if (box != NULL) {
      moonbit_decref(box);
    }
  }
  if (gil_held) {
    jni_gil_source_dec();
  }
}

static void vsync_cb64(int64_t frame_time_ns, void *data) {
  dispatch_vsync_ctx((jni_vsync_ctx_t *)data, frame_time_ns);
}

static void vsync_cb32(long frame_time_ns, void *data) {
  int64_t ts;
  if (sizeof(long) >= 8) {
    ts = (int64_t)frame_time_ns;
  } else {
    struct timespec now_ts;
    int64_t now_ns;
    uint32_t low;
    int64_t reconstructed;
    clock_gettime(CLOCK_MONOTONIC, &now_ts);
    now_ns = (int64_t)now_ts.tv_sec * 1000000000LL + (int64_t)now_ts.tv_nsec;
    low = (uint32_t)(unsigned long)frame_time_ns;
    reconstructed = (now_ns & ~(int64_t)0xFFFFFFFFLL) | (int64_t)low;
    if (reconstructed - now_ns > 0x80000000LL) {
      reconstructed -= 0x100000000LL;
    } else if (now_ns - reconstructed > 0x80000000LL) {
      reconstructed += 0x100000000LL;
    }
    ts = reconstructed;
  }
  dispatch_vsync_ctx((jni_vsync_ctx_t *)data, ts);
}

int32_t jni_ndk_post_vsync(jni_vsync_fn invoke, void *box) {
  AChoreographer *ch;
  jni_vsync_ctx_t *ctx;
  if (invoke == NULL || box == NULL) {
    return -1;
  }
  pthread_once(&g_choreo_once, init_choreo_api);
  ch = AChoreographer_getInstance();
  if (ch == NULL) {
    return -1;
  }
  ctx = (jni_vsync_ctx_t *)calloc(1, sizeof(jni_vsync_ctx_t));
  if (ctx == NULL) {
    return -1;
  }
  moonbit_incref(box);
  ctx->invoke = invoke;
  ctx->box = box;
  /* AChoreographer_getInstance() is per-thread: the frame callback fires on
   * the posting thread's looper. Posted from the main looper thread it is
   * MainOnly and needs no GIL source; from any other looper thread keep the
   * source (AnyThread). */
  ctx->gil_held = jni_on_main_looper_thread() ? 0 : 1;
  if (ctx->gil_held) {
    jni_gil_source_inc();
  }
  if (g_choreo_post64 != NULL) {
    g_choreo_post64(ch, vsync_cb64, ctx);
  } else {
    AChoreographer_postFrameCallback(ch, vsync_cb32, ctx);
  }
  return 0;
}

/* --------------------------------------------------------------------------
 * 2. AndroidBitmap (dlopen libjnigraphics.so) & ANativeWindow CPU presenter
 * -------------------------------------------------------------------------- */

typedef struct {
  int ready;
  void *lib;
  int (*getInfo)(JNIEnv *, jobject, AndroidBitmapInfo *);
  int (*lockPixels)(JNIEnv *, jobject, void **);
  int (*unlockPixels)(JNIEnv *, jobject);
} jni_jnigraphics_api_t;

static jni_jnigraphics_api_t g_jnigraphics;
static pthread_once_t g_jnigraphics_once = PTHREAD_ONCE_INIT;

static int load_ndk_sym(void *lib, const char *name, void *slot, size_t sz) {
  void *sym = dlsym(lib, name);
  if (sym == NULL) {
    return 0;
  }
  memcpy(slot, &sym, sz);
  return 1;
}

static void init_jnigraphics_api(void) {
  void *lib = dlopen("libjnigraphics.so", RTLD_NOW | RTLD_LOCAL);
  if (lib == NULL) {
    return;
  }
  if (!load_ndk_sym(lib, "AndroidBitmap_getInfo", &g_jnigraphics.getInfo,
                    sizeof(g_jnigraphics.getInfo)) ||
      !load_ndk_sym(lib, "AndroidBitmap_lockPixels", &g_jnigraphics.lockPixels,
                    sizeof(g_jnigraphics.lockPixels)) ||
      !load_ndk_sym(lib, "AndroidBitmap_unlockPixels",
                    &g_jnigraphics.unlockPixels,
                    sizeof(g_jnigraphics.unlockPixels))) {
    dlclose(lib);
    memset(&g_jnigraphics, 0, sizeof(g_jnigraphics));
    return;
  }
  g_jnigraphics.lib = lib;
  g_jnigraphics.ready = 1;
}

static const jni_jnigraphics_api_t *ensure_jnigraphics(void) {
  pthread_once(&g_jnigraphics_once, init_jnigraphics_api);
  return g_jnigraphics.ready ? &g_jnigraphics : NULL;
}

static void write_bitmap_info_out(const AndroidBitmapInfo *info,
                                  int32_t *out_info) {
  out_info[0] = (int32_t)info->width;
  out_info[1] = (int32_t)info->height;
  out_info[2] = (int32_t)info->stride;
  out_info[3] = (int32_t)info->format;
  out_info[4] = (int32_t)info->flags;
}

int32_t jni_ndk_bitmap_info(void *bitmap, int32_t *out_info) {
  const jni_jnigraphics_api_t *api = ensure_jnigraphics();
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bmp;
  AndroidBitmapInfo info;
  int rc;
  if (api == NULL) {
    return -3;
  }
  if (env == NULL || bitmap == NULL || out_info == NULL ||
      (int32_t)Moonbit_array_length(out_info) < 5) {
    return -1;
  }
  bmp = peer(bitmap);
  if (bmp == NULL) {
    return -1;
  }
  memset(&info, 0, sizeof(info));
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->getInfo(env, bmp, &info);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS) {
    return -1;
  }
  write_bitmap_info_out(&info, out_info);
  return 0;
}

int32_t jni_ndk_bitmap_read_pixels(void *bitmap, uint8_t *dst,
                                   int32_t dst_offset, int32_t *out_info) {
  const jni_jnigraphics_api_t *api = ensure_jnigraphics();
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bmp;
  AndroidBitmapInfo info;
  void *pixels = NULL;
  int rc;
  int32_t dst_len;
  int64_t total_bytes;
  if (api == NULL) {
    return -3;
  }
  if (env == NULL || bitmap == NULL || dst == NULL || out_info == NULL ||
      (int32_t)Moonbit_array_length(out_info) < 5 || dst_offset < 0) {
    return -1;
  }
  dst_len = (int32_t)Moonbit_array_length(dst);
  if (dst_offset > dst_len) {
    return -1;
  }
  bmp = peer(bitmap);
  if (bmp == NULL) {
    return -1;
  }
  memset(&info, 0, sizeof(info));
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->getInfo(env, bmp, &info);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS) {
    return -1;
  }
  total_bytes = (int64_t)info.stride * (int64_t)info.height;
  if (total_bytes < 0 || total_bytes > (int64_t)(dst_len - dst_offset)) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->lockPixels(env, bmp, &pixels);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS ||
      (total_bytes > 0 && pixels == NULL)) {
    return -1;
  }
  if (total_bytes > 0) {
    memcpy(dst + dst_offset, pixels, (size_t)total_bytes);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    (void)api->unlockPixels(env, bmp);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  write_bitmap_info_out(&info, out_info);
  return 0;
}

int32_t jni_ndk_bitmap_write_pixels(void *bitmap, moonbit_bytes_t src,
                                    int32_t src_offset, int32_t src_len,
                                    int32_t *out_info) {
  const jni_jnigraphics_api_t *api = ensure_jnigraphics();
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bmp;
  AndroidBitmapInfo info;
  void *pixels = NULL;
  int rc;
  int32_t backing_len;
  int64_t total_bytes;
  if (api == NULL) {
    return -3;
  }
  if (env == NULL || bitmap == NULL || src == NULL || out_info == NULL ||
      (int32_t)Moonbit_array_length(out_info) < 5 || src_offset < 0 ||
      src_len < 0) {
    return -1;
  }
  backing_len = (int32_t)Moonbit_array_length(src);
  if (src_offset > backing_len || src_len > backing_len - src_offset) {
    return -1;
  }
  bmp = peer(bitmap);
  if (bmp == NULL) {
    return -1;
  }
  memset(&info, 0, sizeof(info));
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->getInfo(env, bmp, &info);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS) {
    return -1;
  }
  total_bytes = (int64_t)info.stride * (int64_t)info.height;
  if (total_bytes < 0 || total_bytes > (int64_t)src_len) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->lockPixels(env, bmp, &pixels);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS ||
      (total_bytes > 0 && pixels == NULL)) {
    return -1;
  }
  if (total_bytes > 0) {
    memcpy(pixels, src + src_offset, (size_t)total_bytes);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    (void)api->unlockPixels(env, bmp);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  write_bitmap_info_out(&info, out_info);
  return 0;
}

int32_t jni_ndk_bitmap_blit_direct(void *bitmap, void *dst_buf,
                                   int32_t *out_info) {
  const jni_jnigraphics_api_t *api = ensure_jnigraphics();
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bmp;
  jobject buf_obj;
  void *dst_ptr = NULL;
  jlong dst_cap = -1;
  AndroidBitmapInfo info;
  void *pixels = NULL;
  int rc;
  int64_t total_bytes;
  if (api == NULL) {
    return -3;
  }
  if (env == NULL || bitmap == NULL || dst_buf == NULL || out_info == NULL ||
      (int32_t)Moonbit_array_length(out_info) < 5) {
    return -1;
  }
  bmp = peer(bitmap);
  buf_obj = peer(dst_buf);
  if (bmp == NULL || buf_obj == NULL) {
    return -1;
  }
  dst_ptr = (*env)->GetDirectBufferAddress(env, buf_obj);
  dst_cap = (*env)->GetDirectBufferCapacity(env, buf_obj);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (dst_ptr == NULL || dst_cap < 0) {
    return -1;
  }
  memset(&info, 0, sizeof(info));
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->getInfo(env, bmp, &info);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS) {
    return -1;
  }
  total_bytes = (int64_t)info.stride * (int64_t)info.height;
  if (total_bytes < 0 || total_bytes > (int64_t)dst_cap) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = api->lockPixels(env, bmp, &pixels);
    if (rc == ANDROID_BITMAP_RESULT_SUCCESS) {
      if (total_bytes > 0 && pixels != NULL) {
        memcpy(dst_ptr, pixels, (size_t)total_bytes);
      }
      (void)api->unlockPixels(env, bmp);
    }
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return -2;
  }
  if (rc != ANDROID_BITMAP_RESULT_SUCCESS ||
      (total_bytes > 0 && pixels == NULL)) {
    return -1;
  }
  write_bitmap_info_out(&info, out_info);
  return 0;
}

int32_t jni_ndk_native_window_present_rgba(uint64_t window_ptr,
                                           moonbit_bytes_t src,
                                           int32_t src_offset, int32_t src_len,
                                           int32_t width, int32_t height,
                                           int32_t src_stride_bytes) {
  ANativeWindow *win = (ANativeWindow *)(uintptr_t)window_ptr;
  ANativeWindow_Buffer buf;
  int32_t backing_len;
  int64_t row_bytes;
  int64_t needed;
  int32_t rc;
  int32_t copy_w;
  int32_t copy_h;
  int32_t y;
  uint8_t *dst_base;
  const uint8_t *src_base;
  if (win == NULL || src == NULL || src_offset < 0 || src_len < 0 ||
      width <= 0 || height <= 0) {
    return -1;
  }
  backing_len = (int32_t)Moonbit_array_length(src);
  if (src_offset > backing_len || src_len > backing_len - src_offset) {
    return -1;
  }
  row_bytes = (int64_t)width * 4LL;
  if ((int64_t)src_stride_bytes < row_bytes) {
    return -1;
  }
  needed = (int64_t)(height - 1) * (int64_t)src_stride_bytes + row_bytes;
  if (needed > (int64_t)src_len) {
    return -1;
  }
  memset(&buf, 0, sizeof(buf));
  {
    JNI_GIL_RELEASE_SCOPE;
    if (ANativeWindow_getWidth(win) != width ||
        ANativeWindow_getHeight(win) != height ||
        ANativeWindow_getFormat(win) != AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM) {
      (void)ANativeWindow_setBuffersGeometry(
          win, width, height, AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM);
    }
    rc = ANativeWindow_lock(win, &buf, NULL);
  }
  if (rc != 0 || buf.bits == NULL) {
    return -1;
  }
  if (buf.format != AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM &&
      buf.format != AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM) {
    JNI_GIL_RELEASE_SCOPE;
    (void)ANativeWindow_unlockAndPost(win);
    return -1;
  }
  copy_w = width < buf.width ? width : buf.width;
  copy_h = height < buf.height ? height : buf.height;
  dst_base = (uint8_t *)buf.bits;
  src_base = (const uint8_t *)(src + src_offset);
  if (copy_w > 0 && copy_h > 0 && buf.stride >= copy_w) {
    size_t copy_row_bytes = (size_t)copy_w * 4U;
    size_t dst_row_stride = (size_t)buf.stride * 4U;
    size_t src_row_stride = (size_t)src_stride_bytes;
    for (y = 0; y < copy_h; y++) {
      memcpy(dst_base + (size_t)y * dst_row_stride,
             src_base + (size_t)y * src_row_stride, copy_row_bytes);
    }
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = ANativeWindow_unlockAndPost(win);
  }
  return rc == 0 ? 0 : -1;
}

/* --------------------------------------------------------------------------
 * 3. AHardwareBuffer (API 26+)
 * -------------------------------------------------------------------------- */

typedef struct {
  AHardwareBuffer *hb;
} jni_hwbuf_t;

static void hwbuf_dispose_async(void *arg) {
  AHardwareBuffer *hb = (AHardwareBuffer *)arg;
  if (hb != NULL) {
    AHardwareBuffer_release(hb);
  }
}

static void hwbuf_finalize(void *p) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)p;
  if (o != NULL && o->hb != NULL) {
    AHardwareBuffer *hb = o->hb;
    o->hb = NULL;
    /* Offload AHardwareBuffer_release (binder/gralloc IPC) off the GC finalizer. */
    jni_async_dispose_enqueue(hwbuf_dispose_async, hb);
  }
}

static void *make_hwbuf_handle(AHardwareBuffer *hb) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)moonbit_make_external_object(
      hwbuf_finalize, sizeof(jni_hwbuf_t));
  o->hb = hb;
  return o;
}

static int32_t hwbuf_bytes_per_pixel(uint32_t format) {
  switch (format) {
  case AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM:
  case AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM:
  case AHARDWAREBUFFER_FORMAT_R10G10B10A2_UNORM:
  case AHARDWAREBUFFER_FORMAT_D24_UNORM:
  case AHARDWAREBUFFER_FORMAT_D24_UNORM_S8_UINT:
  case AHARDWAREBUFFER_FORMAT_D32_FLOAT:
  case AHARDWAREBUFFER_FORMAT_R16G16_UINT:
    return 4;
  case AHARDWAREBUFFER_FORMAT_R8G8B8_UNORM:
    return 3;
  case AHARDWAREBUFFER_FORMAT_R5G6B5_UNORM:
  case AHARDWAREBUFFER_FORMAT_D16_UNORM:
  case AHARDWAREBUFFER_FORMAT_R16_UINT:
    return 2;
  case AHARDWAREBUFFER_FORMAT_R16G16B16A16_FLOAT:
  case AHARDWAREBUFFER_FORMAT_R10G10B10A10_UNORM:
    return 8;
  case AHARDWAREBUFFER_FORMAT_S8_UINT:
  case AHARDWAREBUFFER_FORMAT_R8_UNORM:
    return 1;
  default:
    return 0;
  }
}

static int hwbuf_compute_layout(const AHardwareBuffer_Desc *desc,
                                uint64_t *out_row_bytes,
                                uint64_t *out_stride_bytes,
                                uint64_t *out_rows) {
  if (desc->layers != 1U || desc->width == 0U || desc->height == 0U) {
    return 0;
  }
  if (desc->format == AHARDWAREBUFFER_FORMAT_BLOB) {
    if (desc->height != 1U) {
      return 0;
    }
    *out_row_bytes = (uint64_t)desc->width;
    *out_stride_bytes =
        (uint64_t)(desc->stride >= desc->width ? desc->stride : desc->width);
    *out_rows = 1ULL;
    return 1;
  }
  {
    int32_t bpp = hwbuf_bytes_per_pixel(desc->format);
    uint64_t stride_px =
        desc->stride >= desc->width ? (uint64_t)desc->stride : (uint64_t)desc->width;
    if (bpp <= 0) {
      return 0;
    }
    *out_row_bytes = (uint64_t)desc->width * (uint64_t)bpp;
    *out_stride_bytes = stride_px * (uint64_t)bpp;
    *out_rows = (uint64_t)desc->height;
    return 1;
  }
}

void *jni_ndk_hwbuf_alloc(int32_t width, int32_t height, int32_t layers,
                          int32_t format, uint64_t usage) {
  AHardwareBuffer_Desc desc;
  AHardwareBuffer *hb = NULL;
  int rc;
  if (width <= 0 || height <= 0 || layers <= 0 || format <= 0) {
    return make_hwbuf_handle(NULL);
  }
  memset(&desc, 0, sizeof(desc));
  desc.width = (uint32_t)width;
  desc.height = (uint32_t)height;
  desc.layers = (uint32_t)layers;
  desc.format = (uint32_t)format;
  desc.usage = usage;
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = AHardwareBuffer_allocate(&desc, &hb);
  }
  if (rc != 0 || hb == NULL) {
    return make_hwbuf_handle(NULL);
  }
  return make_hwbuf_handle(hb);
}

void *jni_ndk_hwbuf_from_java(void *hb_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject obj;
  AHardwareBuffer *hb = NULL;
  if (env == NULL || hb_obj == NULL) {
    return make_hwbuf_handle(NULL);
  }
  obj = peer(hb_obj);
  if (obj == NULL) {
    return make_hwbuf_handle(NULL);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    hb = AHardwareBuffer_fromHardwareBuffer(env, obj);
    if (hb != NULL) {
      AHardwareBuffer_acquire(hb);
    }
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    if (hb != NULL) {
      AHardwareBuffer_release(hb);
      hb = NULL;
    }
  }
  return make_hwbuf_handle(hb);
}

void *jni_ndk_hwbuf_to_java(void *handle) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  AHardwareBuffer *hb;
  jobject local = NULL;
  if (env == NULL || o == NULL || o->hb == NULL) {
    return NULL;
  }
  hb = o->hb;
  AHardwareBuffer_acquire(hb);
  {
    JNI_GIL_RELEASE_SCOPE;
    local = AHardwareBuffer_toHardwareBuffer(env, hb);
    AHardwareBuffer_release(hb);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    if (local != NULL) {
      (*env)->DeleteLocalRef(env, local);
    }
    return NULL;
  }
  if (local == NULL) {
    return NULL;
  }
  return jni_promote(env, local);
}

int32_t jni_ndk_hwbuf_describe(void *handle, int32_t *out_i32,
                               uint64_t *out_u64) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  AHardwareBuffer_Desc desc;
  if (o == NULL || o->hb == NULL || out_i32 == NULL || out_u64 == NULL ||
      (int32_t)Moonbit_array_length(out_i32) < 5 ||
      (int32_t)Moonbit_array_length(out_u64) < 1) {
    return -1;
  }
  memset(&desc, 0, sizeof(desc));
  AHardwareBuffer_describe(o->hb, &desc);
  out_i32[0] = (int32_t)desc.width;
  out_i32[1] = (int32_t)desc.height;
  out_i32[2] = (int32_t)desc.layers;
  out_i32[3] = (int32_t)desc.format;
  out_i32[4] = (int32_t)desc.stride;
  out_u64[0] = desc.usage;
  return 0;
}

uint64_t jni_ndk_hwbuf_raw_ptr(void *handle) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  if (o == NULL || o->hb == NULL) {
    return 0ULL;
  }
  return (uint64_t)(uintptr_t)o->hb;
}

int32_t jni_ndk_hwbuf_read_bytes(void *handle, uint8_t *dst,
                                 int32_t dst_offset) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  AHardwareBuffer *hb;
  AHardwareBuffer_Desc desc;
  uint64_t row_bytes = 0;
  uint64_t stride_bytes = 0;
  uint64_t rows = 0;
  uint64_t total_bytes;
  uint64_t avail;
  uint64_t to_copy;
  uint64_t lock_usage;
  void *vaddr = NULL;
  int rc;
  int32_t dst_len;
  uint64_t copied = 0;
  uint64_t r;
  if (o == NULL || o->hb == NULL || dst == NULL || dst_offset < 0) {
    return -1;
  }
  dst_len = (int32_t)Moonbit_array_length(dst);
  if (dst_offset > dst_len) {
    return -1;
  }
  hb = o->hb;
  memset(&desc, 0, sizeof(desc));
  AHardwareBuffer_describe(hb, &desc);
  if (!hwbuf_compute_layout(&desc, &row_bytes, &stride_bytes, &rows)) {
    return -1;
  }
  total_bytes = row_bytes * rows;
  avail = (uint64_t)(dst_len - dst_offset);
  to_copy = avail < total_bytes ? avail : total_bytes;
  if (to_copy > (uint64_t)INT32_MAX) {
    to_copy = (uint64_t)INT32_MAX;
  }
  if (to_copy == 0ULL) {
    return 0;
  }
  lock_usage = desc.usage & AHARDWAREBUFFER_USAGE_CPU_READ_MASK;
  if (lock_usage == 0ULL) {
    lock_usage = AHARDWAREBUFFER_USAGE_CPU_READ_RARELY;
  }
  AHardwareBuffer_acquire(hb);
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = AHardwareBuffer_lock(hb, lock_usage, -1, NULL, &vaddr);
    if (rc != 0 || vaddr == NULL) {
      if (rc == 0) {
        (void)AHardwareBuffer_unlock(hb, NULL);
      }
      AHardwareBuffer_release(hb);
      rc = -1;
    }
  }
  if (rc != 0 || vaddr == NULL) {
    return -1;
  }
  for (r = 0; r < rows && copied < to_copy; r++) {
    uint64_t rem = to_copy - copied;
    uint64_t chunk = rem < row_bytes ? rem : row_bytes;
    memcpy(dst + dst_offset + copied,
           (const uint8_t *)vaddr + r * stride_bytes, (size_t)chunk);
    copied += chunk;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    (void)AHardwareBuffer_unlock(hb, NULL);
    AHardwareBuffer_release(hb);
  }
  return (int32_t)copied;
}

int32_t jni_ndk_hwbuf_write_bytes(void *handle, moonbit_bytes_t src,
                                  int32_t src_offset, int32_t src_len) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  AHardwareBuffer *hb;
  AHardwareBuffer_Desc desc;
  uint64_t row_bytes = 0;
  uint64_t stride_bytes = 0;
  uint64_t rows = 0;
  uint64_t total_bytes;
  uint64_t to_copy;
  uint64_t lock_usage;
  void *vaddr = NULL;
  int rc;
  int32_t backing_len;
  uint64_t copied = 0;
  uint64_t r;
  if (o == NULL || o->hb == NULL || src == NULL || src_offset < 0 ||
      src_len < 0) {
    return -1;
  }
  backing_len = (int32_t)Moonbit_array_length(src);
  if (src_offset > backing_len || src_len > backing_len - src_offset) {
    return -1;
  }
  hb = o->hb;
  memset(&desc, 0, sizeof(desc));
  AHardwareBuffer_describe(hb, &desc);
  if (!hwbuf_compute_layout(&desc, &row_bytes, &stride_bytes, &rows)) {
    return -1;
  }
  total_bytes = row_bytes * rows;
  to_copy = (uint64_t)src_len < total_bytes ? (uint64_t)src_len : total_bytes;
  if (to_copy > (uint64_t)INT32_MAX) {
    to_copy = (uint64_t)INT32_MAX;
  }
  if (to_copy == 0ULL) {
    return 0;
  }
  lock_usage = desc.usage & AHARDWAREBUFFER_USAGE_CPU_WRITE_MASK;
  if (lock_usage == 0ULL) {
    lock_usage = AHARDWAREBUFFER_USAGE_CPU_WRITE_RARELY;
  }
  AHardwareBuffer_acquire(hb);
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = AHardwareBuffer_lock(hb, lock_usage, -1, NULL, &vaddr);
    if (rc != 0 || vaddr == NULL) {
      if (rc == 0) {
        (void)AHardwareBuffer_unlock(hb, NULL);
      }
      AHardwareBuffer_release(hb);
      rc = -1;
    }
  }
  if (rc != 0 || vaddr == NULL) {
    return -1;
  }
  for (r = 0; r < rows && copied < to_copy; r++) {
    uint64_t rem = to_copy - copied;
    uint64_t chunk = rem < row_bytes ? rem : row_bytes;
    memcpy((uint8_t *)vaddr + r * stride_bytes,
           src + src_offset + copied, (size_t)chunk);
    copied += chunk;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    (void)AHardwareBuffer_unlock(hb, NULL);
    AHardwareBuffer_release(hb);
  }
  return (int32_t)copied;
}

void jni_ndk_hwbuf_close(void *handle) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  if (o != NULL && o->hb != NULL) {
    AHardwareBuffer *hb = o->hb;
    o->hb = NULL;
    JNI_GIL_RELEASE_SCOPE;
    AHardwareBuffer_release(hb);
  }
}

int32_t jni_ndk_hwbuf_is_closed(void *handle) {
  jni_hwbuf_t *o = (jni_hwbuf_t *)handle;
  return (o == NULL || o->hb == NULL) ? 1 : 0;
}

/* --------------------------------------------------------------------------
 * 4. ASensorManager & ALooper
 * -------------------------------------------------------------------------- */

static ASensorManager *get_sensor_manager(void) {
  ASensorManager *mgr = ASensorManager_getInstanceForPackage("opraying.jni");
  if (mgr == NULL) {
    typedef ASensorManager *(*get_inst_fn)(void);
    get_inst_fn fn = NULL;
    void *sym = dlsym(RTLD_DEFAULT, "ASensorManager_getInstance");
    if (sym != NULL) {
      memcpy(&fn, &sym, sizeof(fn));
      mgr = fn();
    }
  }
  return mgr;
}

int32_t jni_ndk_sensor_available(int32_t sensor_type) {
  ASensorManager *mgr;
  const ASensor *sensor;
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = get_sensor_manager();
    sensor = mgr != NULL ? ASensorManager_getDefaultSensor(mgr, sensor_type)
                         : NULL;
  }
  return sensor != NULL ? 1 : 0;
}

typedef struct {
  _Atomic int32_t refs;
  _Atomic int32_t active;
  _Atomic int32_t looper_ref_owned;
  pthread_mutex_t mu;
  int32_t gil_held;
  ASensorManager *mgr;
  ALooper *looper;
  ASensorEventQueue *queue;
  const ASensor *sensor;
  jni_looper_fd_fn invoke;
  void *box;
} jni_sensor_state_t;

typedef struct {
  jni_sensor_state_t *st;
} jni_sensor_stream_t;

static void sensor_state_retain(jni_sensor_state_t *st) {
  atomic_fetch_add_explicit(&st->refs, 1, memory_order_relaxed);
}

static int sensor_state_try_retain(jni_sensor_state_t *st) {
  int32_t cur;
  if (st == NULL) {
    return 0;
  }
  cur = atomic_load_explicit(&st->refs, memory_order_relaxed);
  while (cur > 0) {
    if (atomic_compare_exchange_weak_explicit(
            &st->refs, &cur, cur + 1, memory_order_acq_rel,
            memory_order_relaxed)) {
      return 1;
    }
  }
  return 0;
}

static void sensor_state_release(jni_sensor_state_t *st) {
  if (st == NULL) {
    return;
  }
  if (atomic_fetch_sub_explicit(&st->refs, 1, memory_order_acq_rel) == 1) {
    if (st->looper != NULL) {
      ALooper_release(st->looper);
      st->looper = NULL;
    }
    pthread_mutex_destroy(&st->mu);
    free(st);
  }
}

/* Runs WITHOUT holding the MoonBit GIL (either on async dispose worker or
 * inside JNI_GIL_RELEASE_SCOPE from explicit close). Consumes one ref to st. */
static void sensor_dispose_native(void *arg) {
  jni_sensor_state_t *st = (jni_sensor_state_t *)arg;
  if (st == NULL) {
    return;
  }
  pthread_mutex_lock(&st->mu);
  if (st->queue != NULL) {
    ASensorEventQueue *q = st->queue;
    const ASensor *sensor = st->sensor;
    ASensorManager *mgr = st->mgr;
    st->queue = NULL;
    st->sensor = NULL;
    st->mgr = NULL;
    if (sensor != NULL) {
      (void)ASensorEventQueue_disableSensor(q, sensor);
    }
    if (mgr != NULL) {
      (void)ASensorManager_destroyEventQueue(mgr, q);
    }
  } else {
    st->sensor = NULL;
    st->mgr = NULL;
  }
  pthread_mutex_unlock(&st->mu);
  if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                               memory_order_acq_rel) == 1) {
    sensor_state_release(st);
  }
  sensor_state_release(st);
}

/* Under GIL: mark inactive and drop MoonBit box + GIL source; returns 1 if
 * this caller won the active->0 transition and should dispose native state. */
static int sensor_begin_close_gil(jni_sensor_state_t *st) {
  if (st == NULL) {
    return 0;
  }
  if (atomic_exchange_explicit(&st->active, 0, memory_order_acq_rel) == 0) {
    return 0;
  }
  if (st->box != NULL) {
    void *box = st->box;
    st->box = NULL;
    moonbit_decref(box);
  }
  if (st->gil_held) {
    st->gil_held = 0;
    jni_gil_source_dec();
  }
  return 1;
}

static void sensor_stream_finalize(void *p) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)p;
  if (s != NULL && s->st != NULL) {
    jni_sensor_state_t *st = s->st;
    s->st = NULL;
    if (sensor_begin_close_gil(st)) {
      /* Transfer GC handle's ref to background dispose worker (no GIL release
       * and no blocking IPC inside the GC finalizer). */
      jni_async_dispose_enqueue(sensor_dispose_native, st);
    } else {
      sensor_state_release(st);
    }
  }
}

static void *make_sensor_stream_handle(jni_sensor_state_t *st) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)moonbit_make_external_object(
      sensor_stream_finalize, sizeof(jni_sensor_stream_t));
  s->st = st;
  return s;
}

static int sensor_looper_cb(int fd, int events, void *data) {
  jni_sensor_state_t *st = (jni_sensor_state_t *)data;
  int keep = 0;
  int enqueue_dispose = 0;
  if (st == NULL) {
    return 0;
  }
  if (!sensor_state_try_retain(st)) {
    return 0;
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                 memory_order_acq_rel) == 1) {
      sensor_state_release(st);
    }
    sensor_state_release(st);
    return 0;
  }
  if (!st->gil_held) {
    jni_main_only_check("ASensorEventQueue");
  }
  {
    JNI_GIL_HOLD_SCOPE;
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0 &&
        st->invoke != NULL && st->box != NULL) {
      void *box = st->box;
      jni_looper_fd_fn invoke = st->invoke;
      moonbit_incref(box);
      keep = invoke(box, (int32_t)fd, (int32_t)events) != 0 ? 1 : 0;
      moonbit_decref(box);
      if (!keep && sensor_begin_close_gil(st)) {
        sensor_state_retain(st);
        enqueue_dispose = 1;
      }
    }
  }
  if (enqueue_dispose) {
    jni_async_dispose_enqueue(sensor_dispose_native, st);
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    keep = 0;
  }
  sensor_state_release(st);
  return keep;
}

static void *sensor_open_common(int32_t sensor_type, int32_t sampling_period_us,
                                jni_looper_fd_fn invoke, void *box) {
  ASensorManager *mgr = NULL;
  ALooper *looper = NULL;
  const ASensor *sensor = NULL;
  ASensorEventQueue *queue = NULL;
  jni_sensor_state_t *st = NULL;
  int use_cb = (invoke != NULL && box != NULL) ? 1 : 0;
  int ok = 0;
  st = (jni_sensor_state_t *)calloc(1, sizeof(jni_sensor_state_t));
  if (st == NULL) {
    return make_sensor_stream_handle(NULL);
  }
  atomic_init(&st->refs, use_cb ? 2 : 1);
  atomic_init(&st->active, 1);
  atomic_init(&st->looper_ref_owned, use_cb ? 1 : 0);
  pthread_mutex_init(&st->mu, NULL);
  if (use_cb) {
    st->invoke = invoke;
    st->box = box;
    moonbit_incref(box);
    /* The event queue's ALooper callback fires on this thread's looper:
     * MainOnly (no GIL source) when opened on the main looper thread. */
    if (!jni_on_main_looper_thread()) {
      jni_gil_source_inc();
      st->gil_held = 1;
    }
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = get_sensor_manager();
    if (mgr != NULL) {
      sensor = ASensorManager_getDefaultSensor(mgr, sensor_type);
    }
    if (sensor != NULL) {
      looper = use_cb ? ALooper_forThread()
                      : ALooper_prepare(ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);
      if (looper == NULL && use_cb) {
        looper = ALooper_prepare(ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);
      }
      if (looper != NULL) {
        ALooper_acquire(looper);
        pthread_mutex_lock(&st->mu);
        st->mgr = mgr;
        st->looper = looper;
        st->sensor = sensor;
        if (use_cb) {
          queue = ASensorManager_createEventQueue(
              mgr, looper, ALOOPER_POLL_CALLBACK, sensor_looper_cb, st);
        } else {
          queue = ASensorManager_createEventQueue(mgr, looper, 1, NULL, NULL);
        }
        if (queue != NULL) {
          st->queue = queue;
          if (ASensorEventQueue_enableSensor(queue, sensor) >= 0) {
            int32_t min_delay = ASensor_getMinDelay(sensor);
            if (min_delay > 0 && sampling_period_us > 0) {
              int32_t eff = sampling_period_us > min_delay ? sampling_period_us
                                                           : min_delay;
              (void)ASensorEventQueue_setEventRate(queue, sensor, eff);
            }
            ok = 1;
          } else {
            st->queue = NULL;
            (void)ASensorManager_destroyEventQueue(mgr, queue);
            queue = NULL;
          }
        }
        pthread_mutex_unlock(&st->mu);
      }
    }
  }
  if (!ok) {
    atomic_store_explicit(&st->active, 0, memory_order_release);
    if (st->box != NULL) {
      void *b = st->box;
      st->box = NULL;
      moonbit_decref(b);
    }
    if (st->gil_held) {
      st->gil_held = 0;
      jni_gil_source_dec();
    }
    if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                 memory_order_acq_rel) == 1) {
      sensor_state_release(st);
    }
    sensor_state_release(st);
    return make_sensor_stream_handle(NULL);
  }
  return make_sensor_stream_handle(st);
}

void *jni_ndk_sensor_open(int32_t sensor_type, int32_t sampling_period_us) {
  return sensor_open_common(sensor_type, sampling_period_us, NULL, NULL);
}

void *jni_ndk_sensor_open_cb(int32_t sensor_type, int32_t sampling_period_us,
                             jni_looper_fd_fn invoke, void *box) {
  return sensor_open_common(sensor_type, sampling_period_us, invoke, box);
}

uint64_t jni_ndk_sensor_raw_state(void *handle) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)handle;
  if (s == NULL || s->st == NULL) {
    return 0ULL;
  }
  return (uint64_t)(uintptr_t)s->st;
}

static int32_t sensor_poll_state(jni_sensor_state_t *st, int32_t max_events,
                                 int32_t *out_meta, int64_t *out_ts,
                                 float *out_vals) {
  ASensorEvent stack_evs[32];
  ASensorEvent *evs = stack_evs;
  ssize_t got = 0;
  ssize_t i;
  int32_t cap;
  if (st == NULL ||
      atomic_load_explicit(&st->active, memory_order_acquire) == 0 ||
      max_events <= 0 || out_meta == NULL || out_ts == NULL ||
      out_vals == NULL) {
    return 0;
  }
  cap = max_events;
  if ((int32_t)Moonbit_array_length(out_ts) < cap) {
    cap = (int32_t)Moonbit_array_length(out_ts);
  }
  if ((int32_t)(Moonbit_array_length(out_meta) / 2) < cap) {
    cap = (int32_t)(Moonbit_array_length(out_meta) / 2);
  }
  if ((int32_t)(Moonbit_array_length(out_vals) / 4) < cap) {
    cap = (int32_t)(Moonbit_array_length(out_vals) / 4);
  }
  if (cap <= 0) {
    return 0;
  }
  if (!sensor_state_try_retain(st)) {
    return 0;
  }
  if (cap > 32) {
    evs = (ASensorEvent *)calloc((size_t)cap, sizeof(ASensorEvent));
    if (evs == NULL) {
      evs = stack_evs;
      cap = 32;
    }
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&st->mu);
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0 &&
        st->queue != NULL) {
      got = ASensorEventQueue_getEvents(st->queue, evs, (size_t)cap);
    }
    pthread_mutex_unlock(&st->mu);
  }
  sensor_state_release(st);
  if (got <= 0) {
    if (evs != stack_evs) {
      free(evs);
    }
    return 0;
  }
  if (got > (ssize_t)cap) {
    got = (ssize_t)cap;
  }
  for (i = 0; i < got; i++) {
    const ASensorEvent *e = &evs[i];
    int32_t acc = 0;
    float x = 0.0f;
    float y = 0.0f;
    float z = 0.0f;
    float w = 0.0f;
    if (e->type == ASENSOR_TYPE_STEP_COUNTER) {
      x = (float)e->u64.step_counter;
    } else if (e->type == ASENSOR_TYPE_HEART_RATE) {
      x = e->heart_rate.bpm;
      acc = (int32_t)e->heart_rate.status;
    } else {
      x = e->data[0];
      y = e->data[1];
      z = e->data[2];
      w = e->data[3];
      if (e->type == ASENSOR_TYPE_ACCELEROMETER ||
          e->type == ASENSOR_TYPE_MAGNETIC_FIELD ||
          e->type == ASENSOR_TYPE_GYROSCOPE ||
          e->type == ASENSOR_TYPE_GRAVITY ||
          e->type == ASENSOR_TYPE_LINEAR_ACCELERATION) {
        acc = (int32_t)e->vector.status;
      }
    }
    out_meta[i * 2] = e->type;
    out_meta[i * 2 + 1] = acc;
    out_ts[i] = e->timestamp;
    out_vals[i * 4 + 0] = x;
    out_vals[i * 4 + 1] = y;
    out_vals[i * 4 + 2] = z;
    out_vals[i * 4 + 3] = w;
  }
  if (evs != stack_evs) {
    free(evs);
  }
  return (int32_t)got;
}

int32_t jni_ndk_sensor_poll(void *handle, int32_t max_events,
                            int32_t *out_meta, int64_t *out_ts,
                            float *out_vals) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)handle;
  return sensor_poll_state(s != NULL ? s->st : NULL, max_events, out_meta,
                           out_ts, out_vals);
}

int32_t jni_ndk_sensor_poll_raw(uint64_t raw_st, int32_t max_events,
                                int32_t *out_meta, int64_t *out_ts,
                                float *out_vals) {
  return sensor_poll_state((jni_sensor_state_t *)(uintptr_t)raw_st, max_events,
                           out_meta, out_ts, out_vals);
}

void jni_ndk_sensor_close(void *handle) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)handle;
  if (s != NULL && s->st != NULL) {
    jni_sensor_state_t *st = s->st;
    if (sensor_begin_close_gil(st)) {
      sensor_state_retain(st);
      {
        JNI_GIL_RELEASE_SCOPE;
        sensor_dispose_native(st);
      }
    }
  }
}

int32_t jni_ndk_sensor_is_closed(void *handle) {
  jni_sensor_stream_t *s = (jni_sensor_stream_t *)handle;
  return (s == NULL || s->st == NULL ||
          atomic_load_explicit(&s->st->active, memory_order_acquire) == 0)
             ? 1
             : 0;
}

/* ALooper FD watch (reference-counted state, GIL-safe callback) */

typedef struct {
  _Atomic int32_t refs;
  _Atomic int32_t active;
  _Atomic int32_t looper_ref_owned;
  int32_t gil_held;
  int fd;
  ALooper *looper;
  jni_looper_fd_fn invoke;
  void *box;
} jni_looper_watch_state_t;

typedef struct {
  jni_looper_watch_state_t *st;
} jni_looper_watch_obj_t;

static int looper_watch_try_retain(jni_looper_watch_state_t *st) {
  int32_t cur;
  if (st == NULL) {
    return 0;
  }
  cur = atomic_load_explicit(&st->refs, memory_order_relaxed);
  while (cur > 0) {
    if (atomic_compare_exchange_weak_explicit(
            &st->refs, &cur, cur + 1, memory_order_acq_rel,
            memory_order_relaxed)) {
      return 1;
    }
  }
  return 0;
}

static void looper_watch_release(jni_looper_watch_state_t *st) {
  if (st == NULL) {
    return;
  }
  if (atomic_fetch_sub_explicit(&st->refs, 1, memory_order_acq_rel) == 1) {
    if (st->looper != NULL) {
      ALooper_release(st->looper);
      st->looper = NULL;
    }
    free(st);
  }
}

static void looper_watch_close_state(jni_looper_watch_state_t *st,
                                     int remove_fd) {
  if (st == NULL) {
    return;
  }
  if (atomic_exchange_explicit(&st->active, 0, memory_order_acq_rel) == 0) {
    return;
  }
  if (st->box != NULL) {
    void *box = st->box;
    st->box = NULL;
    moonbit_decref(box);
  }
  if (st->gil_held) {
    st->gil_held = 0;
    jni_gil_source_dec();
  }
  if (st->looper != NULL && remove_fd && st->fd >= 0) {
    ALooper_removeFd(st->looper, st->fd);
  }
  if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                               memory_order_acq_rel) == 1) {
    looper_watch_release(st);
  }
}

static void looper_watch_finalize(void *p) {
  jni_looper_watch_obj_t *obj = (jni_looper_watch_obj_t *)p;
  if (obj != NULL && obj->st != NULL) {
    jni_looper_watch_state_t *st = obj->st;
    obj->st = NULL;
    looper_watch_close_state(st, 1);
    looper_watch_release(st);
  }
}

static int looper_watch_cb(int fd, int events, void *data) {
  jni_looper_watch_state_t *st = (jni_looper_watch_state_t *)data;
  int keep = 0;
  if (st == NULL) {
    return 0;
  }
  if (!looper_watch_try_retain(st)) {
    return 0;
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                 memory_order_acq_rel) == 1) {
      looper_watch_release(st);
    }
    looper_watch_release(st);
    return 0;
  }
  if (!st->gil_held) {
    jni_main_only_check("ALooper fd watch");
  }
  {
    JNI_GIL_HOLD_SCOPE;
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0 &&
        st->invoke != NULL && st->box != NULL) {
      void *box = st->box;
      jni_looper_fd_fn invoke = st->invoke;
      moonbit_incref(box);
      keep = invoke(box, (int32_t)fd, (int32_t)events) != 0 ? 1 : 0;
      moonbit_decref(box);
      if (!keep) {
        looper_watch_close_state(st, 0);
      }
    }
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    keep = 0;
    if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                 memory_order_acq_rel) == 1) {
      looper_watch_release(st);
    }
  }
  looper_watch_release(st);
  return keep;
}

void *jni_ndk_looper_watch_fd(int32_t fd, int32_t events,
                              jni_looper_fd_fn invoke, void *box) {
  jni_looper_watch_obj_t *obj =
      (jni_looper_watch_obj_t *)moonbit_make_external_object(
          looper_watch_finalize, sizeof(jni_looper_watch_obj_t));
  ALooper *looper;
  jni_looper_watch_state_t *st;
  obj->st = NULL;
  if (fd < 0 || invoke == NULL || box == NULL) {
    return obj;
  }
  looper = ALooper_forThread();
  if (looper == NULL) {
    return obj;
  }
  st = (jni_looper_watch_state_t *)calloc(1, sizeof(jni_looper_watch_state_t));
  if (st == NULL) {
    return obj;
  }
  atomic_init(&st->refs, 2); /* handle ref + ALooper registration ref */
  atomic_init(&st->active, 1);
  atomic_init(&st->looper_ref_owned, 1);
  st->fd = (int)fd;
  st->invoke = invoke;
  moonbit_incref(box);
  st->box = box;
  /* ALooper fd callbacks fire on the registering thread's looper: MainOnly
   * (no GIL source) when registered on the main looper thread. */
  if (!jni_on_main_looper_thread()) {
    jni_gil_source_inc();
    st->gil_held = 1;
  }
  ALooper_acquire(looper);
  st->looper = looper;
  if (ALooper_addFd(looper, (int)fd, ALOOPER_POLL_CALLBACK, (int)events,
                    looper_watch_cb, st) == -1) {
    atomic_store_explicit(&st->looper_ref_owned, 0, memory_order_release);
    st->looper = NULL;
    ALooper_release(looper);
    if (st->gil_held) {
      st->gil_held = 0;
      jni_gil_source_dec();
    }
    st->box = NULL;
    moonbit_decref(box);
    atomic_store_explicit(&st->active, 0, memory_order_release);
    free(st);
    return obj;
  }
  obj->st = st;
  return obj;
}

int32_t jni_ndk_looper_watch_is_active(void *handle) {
  jni_looper_watch_obj_t *obj = (jni_looper_watch_obj_t *)handle;
  if (obj == NULL || obj->st == NULL) {
    return 0;
  }
  return atomic_load_explicit(&obj->st->active, memory_order_acquire) != 0 ? 1
                                                                           : 0;
}

void jni_ndk_looper_watch_close(void *handle) {
  jni_looper_watch_obj_t *obj = (jni_looper_watch_obj_t *)handle;
  if (obj != NULL && obj->st != NULL) {
    looper_watch_close_state(obj->st, 1);
  }
}

/* --------------------------------------------------------------------------
 * 5. ASharedMemory (API 26+)
 * -------------------------------------------------------------------------- */

int32_t jni_ndk_shared_memory_create(moonbit_bytes_t name, int32_t size) {
  char name_s[256];
  char *name_h = NULL;
  const char *name_p = NULL;
  int fd;
  if (name == NULL || size <= 0) {
    return -1;
  }
  if (!jni_bytes_to_cstr(name, name_s, sizeof(name_s), &name_h, &name_p)) {
    jni_cstr_free(name_h);
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    fd = ASharedMemory_create(name_p, (size_t)size);
  }
  jni_cstr_free(name_h);
  return fd >= 0 ? (int32_t)fd : -1;
}

int64_t jni_ndk_shared_memory_size(int32_t fd) {
  size_t sz;
  if (fd < 0) {
    return -1LL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    sz = ASharedMemory_getSize((int)fd);
  }
  return (int64_t)sz;
}

int32_t jni_ndk_shared_memory_set_prot(int32_t fd, int32_t prot) {
  int rc;
  if (fd < 0) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    rc = ASharedMemory_setProt((int)fd, (int)prot);
  }
  return rc == 0 ? 1 : 0;
}

/* --------------------------------------------------------------------------
 * 6. Batch MotionEvent & Wear OS Rotary Axis Reader
 * -------------------------------------------------------------------------- */

typedef struct {
  jclass cls;
  jmethodID get_action_masked;
  jmethodID get_action_index;
  jmethodID get_pointer_count;
  jmethodID get_history_size;
  jmethodID get_event_time;
  jmethodID get_button_state;
  jmethodID get_meta_state;
  jmethodID get_axis_value;
  jmethodID get_pointer_id;
  jmethodID get_tool_type;
  jmethodID get_x;
  jmethodID get_y;
  jmethodID get_pressure;
  jmethodID get_size;
  jmethodID get_hist_x;
  jmethodID get_hist_y;
  int initialized;
} jni_motion_ids_t;

static pthread_mutex_t g_motion_mu = PTHREAD_MUTEX_INITIALIZER;
static jni_motion_ids_t g_motion_ids = {0};

static int ensure_motion_ids(JNIEnv *env) {
  int ok;
  pthread_mutex_lock(&g_motion_mu);
  if (!g_motion_ids.initialized) {
    jclass local = (*env)->FindClass(env, "android/view/MotionEvent");
    if (local != NULL) {
      jclass global = (jclass)(*env)->NewGlobalRef(env, local);
      (*env)->DeleteLocalRef(env, local);
      if (global != NULL) {
        g_motion_ids.cls = global;
        g_motion_ids.get_action_masked =
            (*env)->GetMethodID(env, global, "getActionMasked", "()I");
        g_motion_ids.get_action_index =
            (*env)->GetMethodID(env, global, "getActionIndex", "()I");
        g_motion_ids.get_pointer_count =
            (*env)->GetMethodID(env, global, "getPointerCount", "()I");
        g_motion_ids.get_history_size =
            (*env)->GetMethodID(env, global, "getHistorySize", "()I");
        g_motion_ids.get_event_time =
            (*env)->GetMethodID(env, global, "getEventTime", "()J");
        g_motion_ids.get_button_state =
            (*env)->GetMethodID(env, global, "getButtonState", "()I");
        g_motion_ids.get_meta_state =
            (*env)->GetMethodID(env, global, "getMetaState", "()I");
        g_motion_ids.get_axis_value =
            (*env)->GetMethodID(env, global, "getAxisValue", "(I)F");
        g_motion_ids.get_pointer_id =
            (*env)->GetMethodID(env, global, "getPointerId", "(I)I");
        g_motion_ids.get_tool_type =
            (*env)->GetMethodID(env, global, "getToolType", "(I)I");
        g_motion_ids.get_x = (*env)->GetMethodID(env, global, "getX", "(I)F");
        g_motion_ids.get_y = (*env)->GetMethodID(env, global, "getY", "(I)F");
        g_motion_ids.get_pressure =
            (*env)->GetMethodID(env, global, "getPressure", "(I)F");
        g_motion_ids.get_size =
            (*env)->GetMethodID(env, global, "getSize", "(I)F");
        g_motion_ids.get_hist_x =
            (*env)->GetMethodID(env, global, "getHistoricalX", "(II)F");
        g_motion_ids.get_hist_y =
            (*env)->GetMethodID(env, global, "getHistoricalY", "(II)F");
        if ((*env)->ExceptionCheck(env)) {
          (*env)->ExceptionClear(env);
        }
      }
    } else if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    g_motion_ids.initialized = 1;
  }
  ok = (g_motion_ids.cls != NULL && g_motion_ids.get_action_masked != NULL &&
        g_motion_ids.get_pointer_count != NULL && g_motion_ids.get_x != NULL &&
        g_motion_ids.get_y != NULL);
  pthread_mutex_unlock(&g_motion_mu);
  return ok;
}

int32_t jni_ndk_motion_event_read(void *ev_obj, int32_t include_history,
                                  int32_t *out_hdr, int64_t *out_time,
                                  float *out_axes, int32_t max_ptrs,
                                  int32_t *out_ptr_meta, float *out_ptr_vals,
                                  int32_t max_hist_floats, float *out_hist_xy) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject obj;
  int32_t hdr[6] = {0, 0, 0, 0, 0, 0};
  int64_t ev_time = 0;
  float axes[3] = {0.0f, 0.0f, 0.0f};
  int32_t ptr_meta_stack[32];
  float ptr_vals_stack[64];
  float hist_stack[64];
  int32_t *ptr_meta_buf = ptr_meta_stack;
  float *ptr_vals_buf = ptr_vals_stack;
  float *hist_buf = hist_stack;
  int32_t *ptr_meta_heap = NULL;
  float *ptr_vals_heap = NULL;
  float *hist_heap = NULL;
  int32_t n_ptrs = 0;
  int32_t hist_written = 0;
  int failed = 0;
  if (env == NULL || ev_obj == NULL || out_hdr == NULL || out_time == NULL ||
      out_axes == NULL || out_ptr_meta == NULL || out_ptr_vals == NULL ||
      max_ptrs < 0 || max_hist_floats < 0) {
    return -1;
  }
  if ((int32_t)Moonbit_array_length(out_hdr) < 6 ||
      (int32_t)Moonbit_array_length(out_time) < 1 ||
      (int32_t)Moonbit_array_length(out_axes) < 3 ||
      (int64_t)Moonbit_array_length(out_ptr_meta) < (int64_t)max_ptrs * 2LL ||
      (int64_t)Moonbit_array_length(out_ptr_vals) < (int64_t)max_ptrs * 4LL) {
    return -1;
  }
  if (include_history && max_hist_floats >= 2) {
    if (out_hist_xy == NULL ||
        (int32_t)Moonbit_array_length(out_hist_xy) < max_hist_floats) {
      return -1;
    }
  }
  obj = peer(ev_obj);
  if (obj == NULL) {
    return -1;
  }
  if (max_ptrs > 16) {
    ptr_meta_heap = (int32_t *)malloc((size_t)max_ptrs * 2U * sizeof(int32_t));
    ptr_vals_heap = (float *)malloc((size_t)max_ptrs * 4U * sizeof(float));
    if (ptr_meta_heap == NULL || ptr_vals_heap == NULL) {
      free(ptr_meta_heap);
      free(ptr_vals_heap);
      return -1;
    }
    ptr_meta_buf = ptr_meta_heap;
    ptr_vals_buf = ptr_vals_heap;
  }
  if (include_history && max_hist_floats > 64) {
    hist_heap = (float *)malloc((size_t)max_hist_floats * sizeof(float));
    if (hist_heap == NULL) {
      free(ptr_meta_heap);
      free(ptr_vals_heap);
      return -1;
    }
    hist_buf = hist_heap;
  }
#define MOTION_CHECK_EX()                                                      \
  do {                                                                         \
    if ((*env)->ExceptionCheck(env)) {                                         \
      jni_capture_exception(env);                                              \
      failed = 1;                                                              \
      goto motion_done_gil;                                                    \
    }                                                                          \
  } while (0)
  {
    JNI_GIL_RELEASE_SCOPE;
    int32_t ptr_count = 0;
    int32_t hist_size = 0;
    if (!ensure_motion_ids(env)) {
      failed = 1;
      goto motion_done_gil;
    }
    hdr[0] = (int32_t)(*env)->CallIntMethod(env, obj,
                                            g_motion_ids.get_action_masked);
    MOTION_CHECK_EX();
    hdr[1] = (int32_t)(*env)->CallIntMethod(env, obj,
                                            g_motion_ids.get_action_index);
    MOTION_CHECK_EX();
    ptr_count = (int32_t)(*env)->CallIntMethod(env, obj,
                                               g_motion_ids.get_pointer_count);
    MOTION_CHECK_EX();
    hist_size = (int32_t)(*env)->CallIntMethod(env, obj,
                                               g_motion_ids.get_history_size);
    MOTION_CHECK_EX();
    hdr[4] = (int32_t)(*env)->CallIntMethod(env, obj,
                                            g_motion_ids.get_button_state);
    MOTION_CHECK_EX();
    hdr[5] = (int32_t)(*env)->CallIntMethod(env, obj,
                                            g_motion_ids.get_meta_state);
    MOTION_CHECK_EX();
    ev_time = (int64_t)(*env)->CallLongMethod(env, obj,
                                              g_motion_ids.get_event_time);
    MOTION_CHECK_EX();
    /* AXIS_VSCROLL = 9, AXIS_HSCROLL = 10, AXIS_SCROLL (Wear OS rotary) = 26 */
    axes[0] = (float)(*env)->CallFloatMethod(env, obj,
                                             g_motion_ids.get_axis_value,
                                             (jint)9);
    MOTION_CHECK_EX();
    axes[1] = (float)(*env)->CallFloatMethod(env, obj,
                                             g_motion_ids.get_axis_value,
                                             (jint)10);
    MOTION_CHECK_EX();
    axes[2] = (float)(*env)->CallFloatMethod(env, obj,
                                             g_motion_ids.get_axis_value,
                                             (jint)26);
    MOTION_CHECK_EX();
    n_ptrs = ptr_count < 0 ? 0 : (ptr_count > max_ptrs ? max_ptrs : ptr_count);
    hdr[2] = n_ptrs;
    for (int32_t i = 0; i < n_ptrs; i++) {
      ptr_meta_buf[i * 2 + 0] = (int32_t)(*env)->CallIntMethod(
          env, obj, g_motion_ids.get_pointer_id, (jint)i);
      MOTION_CHECK_EX();
      ptr_meta_buf[i * 2 + 1] = (int32_t)(*env)->CallIntMethod(
          env, obj, g_motion_ids.get_tool_type, (jint)i);
      MOTION_CHECK_EX();
      ptr_vals_buf[i * 4 + 0] =
          (float)(*env)->CallFloatMethod(env, obj, g_motion_ids.get_x, (jint)i);
      MOTION_CHECK_EX();
      ptr_vals_buf[i * 4 + 1] =
          (float)(*env)->CallFloatMethod(env, obj, g_motion_ids.get_y, (jint)i);
      MOTION_CHECK_EX();
      ptr_vals_buf[i * 4 + 2] = (float)(*env)->CallFloatMethod(
          env, obj, g_motion_ids.get_pressure, (jint)i);
      MOTION_CHECK_EX();
      ptr_vals_buf[i * 4 + 3] = (float)(*env)->CallFloatMethod(
          env, obj, g_motion_ids.get_size, (jint)i);
      MOTION_CHECK_EX();
    }
    if (include_history && hist_size > 0 && n_ptrs > 0 && out_hist_xy != NULL &&
        max_hist_floats >= 2) {
      for (int32_t h = 0; h < hist_size && hist_written + 2 <= max_hist_floats;
           h++) {
        hist_buf[hist_written++] = (float)(*env)->CallFloatMethod(
            env, obj, g_motion_ids.get_hist_x, (jint)0, (jint)h);
        MOTION_CHECK_EX();
        hist_buf[hist_written++] = (float)(*env)->CallFloatMethod(
            env, obj, g_motion_ids.get_hist_y, (jint)0, (jint)h);
        MOTION_CHECK_EX();
      }
    }
    hdr[3] = hist_written;
  motion_done_gil:;
  }
#undef MOTION_CHECK_EX
  if (!failed) {
    memcpy(out_hdr, hdr, 6U * sizeof(int32_t));
    out_time[0] = ev_time;
    memcpy(out_axes, axes, 3U * sizeof(float));
    if (n_ptrs > 0) {
      memcpy(out_ptr_meta, ptr_meta_buf, (size_t)n_ptrs * 2U * sizeof(int32_t));
      memcpy(out_ptr_vals, ptr_vals_buf, (size_t)n_ptrs * 4U * sizeof(float));
    }
    if (hist_written > 0 && out_hist_xy != NULL) {
      memcpy(out_hist_xy, hist_buf, (size_t)hist_written * sizeof(float));
    }
  }
  free(ptr_meta_heap);
  free(ptr_vals_heap);
  free(hist_heap);
  return failed ? -1 : 0;
}

#else

static void ndk_host_noop_finalize(void *p) { (void)p; }

static void *ndk_host_empty_handle(void) {
  void **p = (void **)moonbit_make_external_object(ndk_host_noop_finalize,
                                                   sizeof(void *));
  *p = NULL;
  return p;
}

int32_t jni_ndk_supported(void) { return 0; }

uint64_t jni_ndk_asset_manager_from_java(void *asset_manager) {
  (void)asset_manager;
  return 0;
}

int32_t jni_ndk_asset_open_fd(void *asset_manager, moonbit_bytes_t path,
                              int64_t *out_meta) {
  (void)asset_manager;
  (void)path;
  (void)out_meta;
  return -1;
}

moonbit_bytes_t jni_ndk_asset_read_bytes(void *asset_manager,
                                         moonbit_bytes_t path,
                                         int32_t *out_ok) {
  (void)asset_manager;
  (void)path;
  if (out_ok != NULL) {
    out_ok[0] = 0;
  }
  return moonbit_make_bytes(0, 0);
}

uint64_t jni_ndk_native_window_from_surface(void *surface) {
  (void)surface;
  return 0;
}

int32_t jni_ndk_native_window_width(uint64_t window_ptr) {
  (void)window_ptr;
  return -1;
}

int32_t jni_ndk_native_window_height(uint64_t window_ptr) {
  (void)window_ptr;
  return -1;
}

int32_t jni_ndk_native_window_format(uint64_t window_ptr) {
  (void)window_ptr;
  return -1;
}

int32_t jni_ndk_native_window_set_buffers_geometry(uint64_t window_ptr,
                                                   int32_t width,
                                                   int32_t height,
                                                   int32_t format) {
  (void)window_ptr;
  (void)width;
  (void)height;
  (void)format;
  return -1;
}

void jni_ndk_native_window_release(uint64_t window_ptr) { (void)window_ptr; }

void *jni_ndk_nw_from_surface(void *surface) {
  (void)surface;
  return ndk_host_empty_handle();
}

int32_t jni_ndk_nw_width(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_ndk_nw_height(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_ndk_nw_format(void *handle) {
  (void)handle;
  return -1;
}

int32_t jni_ndk_nw_set_buffers_geometry(void *handle, int32_t width,
                                        int32_t height, int32_t format) {
  (void)handle;
  (void)width;
  (void)height;
  (void)format;
  return -1;
}

uint64_t jni_ndk_nw_raw_ptr(void *handle) {
  (void)handle;
  return 0ULL;
}

void jni_ndk_nw_close(void *handle) { (void)handle; }

int32_t jni_ndk_nw_is_closed(void *handle) {
  (void)handle;
  return 1;
}

int32_t jni_ndk_nw_present_rgba(void *handle, moonbit_bytes_t src,
                                int32_t src_offset, int32_t src_len,
                                int32_t width, int32_t height,
                                int32_t src_stride_bytes) {
  (void)handle;
  (void)src;
  (void)src_offset;
  (void)src_len;
  (void)width;
  (void)height;
  (void)src_stride_bytes;
  return -1;
}

int32_t jni_ndk_post_vsync(jni_vsync_fn invoke, void *box) {
  (void)invoke;
  (void)box;
  return -1;
}

int32_t jni_ndk_bitmap_info(void *bitmap, int32_t *out_info) {
  (void)bitmap;
  (void)out_info;
  return -3;
}

int32_t jni_ndk_bitmap_read_pixels(void *bitmap, uint8_t *dst,
                                   int32_t dst_offset, int32_t *out_info) {
  (void)bitmap;
  (void)dst;
  (void)dst_offset;
  (void)out_info;
  return -3;
}

int32_t jni_ndk_bitmap_write_pixels(void *bitmap, moonbit_bytes_t src,
                                    int32_t src_offset, int32_t src_len,
                                    int32_t *out_info) {
  (void)bitmap;
  (void)src;
  (void)src_offset;
  (void)src_len;
  (void)out_info;
  return -3;
}

int32_t jni_ndk_bitmap_blit_direct(void *bitmap, void *dst_buf,
                                   int32_t *out_info) {
  (void)bitmap;
  (void)dst_buf;
  (void)out_info;
  return -3;
}

int32_t jni_ndk_native_window_present_rgba(uint64_t window_ptr,
                                           moonbit_bytes_t src,
                                           int32_t src_offset, int32_t src_len,
                                           int32_t width, int32_t height,
                                           int32_t src_stride_bytes) {
  (void)window_ptr;
  (void)src;
  (void)src_offset;
  (void)src_len;
  (void)width;
  (void)height;
  (void)src_stride_bytes;
  return -1;
}

void *jni_ndk_hwbuf_alloc(int32_t width, int32_t height, int32_t layers,
                          int32_t format, uint64_t usage) {
  (void)width;
  (void)height;
  (void)layers;
  (void)format;
  (void)usage;
  return ndk_host_empty_handle();
}

void *jni_ndk_hwbuf_from_java(void *hb_obj) {
  (void)hb_obj;
  return ndk_host_empty_handle();
}

void *jni_ndk_hwbuf_to_java(void *handle) {
  (void)handle;
  return NULL;
}

int32_t jni_ndk_hwbuf_describe(void *handle, int32_t *out_i32,
                               uint64_t *out_u64) {
  (void)handle;
  (void)out_i32;
  (void)out_u64;
  return -1;
}

uint64_t jni_ndk_hwbuf_raw_ptr(void *handle) {
  (void)handle;
  return 0ULL;
}

int32_t jni_ndk_hwbuf_read_bytes(void *handle, uint8_t *dst,
                                 int32_t dst_offset) {
  (void)handle;
  (void)dst;
  (void)dst_offset;
  return -1;
}

int32_t jni_ndk_hwbuf_write_bytes(void *handle, moonbit_bytes_t src,
                                  int32_t src_offset, int32_t src_len) {
  (void)handle;
  (void)src;
  (void)src_offset;
  (void)src_len;
  return -1;
}

void jni_ndk_hwbuf_close(void *handle) { (void)handle; }

int32_t jni_ndk_hwbuf_is_closed(void *handle) {
  (void)handle;
  return 1;
}

int32_t jni_ndk_sensor_available(int32_t sensor_type) {
  (void)sensor_type;
  return 0;
}

void *jni_ndk_sensor_open(int32_t sensor_type, int32_t sampling_period_us) {
  (void)sensor_type;
  (void)sampling_period_us;
  return ndk_host_empty_handle();
}

void *jni_ndk_sensor_open_cb(int32_t sensor_type, int32_t sampling_period_us,
                             jni_looper_fd_fn invoke, void *box) {
  (void)sensor_type;
  (void)sampling_period_us;
  (void)invoke;
  (void)box;
  return ndk_host_empty_handle();
}

uint64_t jni_ndk_sensor_raw_state(void *handle) {
  (void)handle;
  return 0ULL;
}

int32_t jni_ndk_sensor_poll(void *handle, int32_t max_events,
                            int32_t *out_meta, int64_t *out_ts,
                            float *out_vals) {
  (void)handle;
  (void)max_events;
  (void)out_meta;
  (void)out_ts;
  (void)out_vals;
  return 0;
}

int32_t jni_ndk_sensor_poll_raw(uint64_t raw_st, int32_t max_events,
                                int32_t *out_meta, int64_t *out_ts,
                                float *out_vals) {
  (void)raw_st;
  (void)max_events;
  (void)out_meta;
  (void)out_ts;
  (void)out_vals;
  return 0;
}

void jni_ndk_sensor_close(void *handle) { (void)handle; }

int32_t jni_ndk_sensor_is_closed(void *handle) {
  (void)handle;
  return 1;
}

void *jni_ndk_looper_watch_fd(int32_t fd, int32_t events,
                              jni_looper_fd_fn invoke, void *box) {
  (void)fd;
  (void)events;
  (void)invoke;
  (void)box;
  return ndk_host_empty_handle();
}

int32_t jni_ndk_looper_watch_is_active(void *handle) {
  (void)handle;
  return 0;
}

void jni_ndk_looper_watch_close(void *handle) { (void)handle; }

int32_t jni_ndk_shared_memory_create(moonbit_bytes_t name, int32_t size) {
  (void)name;
  (void)size;
  return -1;
}

int64_t jni_ndk_shared_memory_size(int32_t fd) {
  (void)fd;
  return -1LL;
}

int32_t jni_ndk_shared_memory_set_prot(int32_t fd, int32_t prot) {
  (void)fd;
  (void)prot;
  return 0;
}

int32_t jni_ndk_motion_event_read(void *ev_obj, int32_t include_history,
                                  int32_t *out_hdr, int64_t *out_time,
                                  float *out_axes, int32_t max_ptrs,
                                  int32_t *out_ptr_meta, float *out_ptr_vals,
                                  int32_t max_hist_floats, float *out_hist_xy) {
  (void)ev_obj;
  (void)include_history;
  (void)out_hdr;
  (void)out_time;
  (void)out_axes;
  (void)max_ptrs;
  (void)out_ptr_meta;
  (void)out_ptr_vals;
  (void)max_hist_floats;
  (void)out_hist_xy;
  return -1;
}

#endif
