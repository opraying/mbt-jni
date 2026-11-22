#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"

#ifdef __ANDROID__

#include <limits.h>
#include <unistd.h>
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>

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
  off64_t start = 0;
  off64_t len = 0;
  int fd = -1;
  if (env == NULL || asset_manager == NULL || path == NULL || out_meta == NULL) {
    return -1;
  }
  mgr_obj = peer(asset_manager);
  if (mgr_obj == NULL) {
    return -1;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = AAssetManager_fromJava(env, mgr_obj);
    if (mgr != NULL) {
      asset = AAssetManager_open(mgr, (const char *)path, AASSET_MODE_UNKNOWN);
      if (asset != NULL) {
        fd = AAsset_openFileDescriptor64(asset, &start, &len);
        AAsset_close(asset);
      }
    }
  }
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
  const void *buf = NULL;
  off64_t len = 0;
  moonbit_bytes_t out;
  if (out_ok != NULL) {
    out_ok[0] = 0;
  }
  if (env == NULL || asset_manager == NULL || path == NULL || out_ok == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  mgr_obj = peer(asset_manager);
  if (mgr_obj == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    mgr = AAssetManager_fromJava(env, mgr_obj);
    if (mgr != NULL) {
      asset = AAssetManager_open(mgr, (const char *)path, AASSET_MODE_BUFFER);
      if (asset != NULL) {
        len = AAsset_getLength64(asset);
        if (len > 0 && len <= (off64_t)INT32_MAX) {
          buf = AAsset_getBuffer(asset);
        }
      }
    }
  }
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
    JNI_GIL_RELEASE_SCOPE;
    AAsset_close(asset);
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

#else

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

#endif
