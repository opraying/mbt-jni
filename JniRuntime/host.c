#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>

#include "moonbit.h"
#include "jni_common.h"

typedef void (*host_fn)(void *closure);

static host_fn g_life_invoke;
static void *g_life_closure;
static int32_t g_life_kind;
static void *g_life_self;
static int32_t g_life_i32[2];
static int32_t g_life_bool_ret;
static void *g_life_objs[2];
static int32_t g_host_handles;
static int g_runtime_ready;

typedef struct {
  host_fn invoke;
  void *closure;
} adapter_slot_t;

static pthread_mutex_t g_adapters_lock = PTHREAD_MUTEX_INITIALIZER;
static adapter_slot_t **g_adapters;
static int32_t g_adapters_cap;
static int32_t g_adapter_op;
static int32_t g_adapter_index;
static void *g_adapter_args[2];
static int32_t g_adapter_i32;
static int64_t g_adapter_i64;
static void *g_adapter_obj;

static host_fn g_save_invoke;
static void *g_save_closure;
static host_fn g_restore_invoke;
static void *g_restore_closure;
static void *g_state_bundle;

static host_fn g_app_life_invoke;
static void *g_app_life_closure;
static int32_t g_app_life_kind;
static void *g_app_life_self;
static int32_t g_app_life_i32;
static void *g_app_life_obj;

int32_t jni_app_life_kind(void) { return g_app_life_kind; }

void *jni_app_life_self(void) {
  if (g_app_life_self != NULL) {
    moonbit_incref(g_app_life_self);
  }
  return g_app_life_self;
}

int32_t jni_app_life_i32(void) { return g_app_life_i32; }

void *jni_app_life_obj(void) {
  if (g_app_life_obj != NULL) {
    moonbit_incref(g_app_life_obj);
  }
  return g_app_life_obj;
}

void jni_set_app_life(host_fn invoke, void *closure) {
  void *old = g_app_life_closure;
  if (closure != NULL) {
    moonbit_incref(closure);
    g_host_handles += 1;
  }
  g_app_life_invoke = invoke;
  g_app_life_closure = closure;
  if (old != NULL) {
    moonbit_decref(old);
    g_host_handles -= 1;
  }
}

void jni_set_state_hooks(host_fn save_invoke, void *save_closure,
                         host_fn restore_invoke, void *restore_closure) {
  void *old_save = g_save_closure;
  void *old_restore = g_restore_closure;
  if (save_closure != NULL) {
    moonbit_incref(save_closure);
    g_host_handles += 1;
  }
  if (restore_closure != NULL) {
    moonbit_incref(restore_closure);
    g_host_handles += 1;
  }
  g_save_invoke = save_invoke;
  g_save_closure = save_closure;
  g_restore_invoke = restore_invoke;
  g_restore_closure = restore_closure;
  if (old_save != NULL) {
    moonbit_decref(old_save);
    g_host_handles -= 1;
  }
  if (old_restore != NULL) {
    moonbit_decref(old_restore);
    g_host_handles -= 1;
  }
}

void *jni_state_bundle(void) {
  if (g_state_bundle != NULL) {
    moonbit_incref(g_state_bundle);
  }
  return g_state_bundle;
}

void jni_mark_runtime_ready(void) {
  __atomic_store_n(&g_runtime_ready, 1, __ATOMIC_RELEASE);
}

int32_t jni_host_handles(void) { return g_host_handles; }

int32_t jni_life_kind(void) { return g_life_kind; }

void *jni_life_self(void) {
  if (g_life_self != NULL) {
    moonbit_incref(g_life_self);
  }
  return g_life_self;
}

int32_t jni_life_i32(int32_t index) {
  if (index < 0 || index > 1) {
    return 0;
  }
  return g_life_i32[index];
}

void *jni_life_obj(int32_t index) {
  if (index < 0 || index > 1) {
    return NULL;
  }
  if (g_life_objs[index] != NULL) {
    moonbit_incref(g_life_objs[index]);
  }
  return g_life_objs[index];
}

void jni_life_set_handled(int32_t handled) {
  g_life_bool_ret = handled ? 1 : 0;
}

void jni_set_life(host_fn invoke, void *closure) {
  void *old = g_life_closure;
  if (closure != NULL) {
    moonbit_incref(closure);
    g_host_handles += 1;
  }
  g_life_invoke = invoke;
  g_life_closure = closure;
  if (old != NULL) {
    moonbit_decref(old);
    g_host_handles -= 1;
  }
}

int32_t jni_adapter_op(void) { return g_adapter_op; }

int32_t jni_adapter_index(void) { return g_adapter_index; }

void *jni_adapter_arg(int32_t index) {
  if (index < 0 || index > 1) {
    return NULL;
  }
  if (g_adapter_args[index] != NULL) {
    moonbit_incref(g_adapter_args[index]);
  }
  return g_adapter_args[index];
}

void jni_adapter_set_i32(int32_t value) { g_adapter_i32 = value; }

void jni_adapter_set_i64(int64_t value) { g_adapter_i64 = value; }

static void host_keep_return(void *value);

void jni_adapter_set_obj(void *value) { host_keep_return(value); }

static adapter_slot_t *adapter_take_locked(int64_t handle, host_fn *out_inv,
                                           void **out_closure) {
  void *closure = (void *)(intptr_t)handle;
  int32_t i;
  if (closure == NULL) {
    return NULL;
  }
  for (i = 0; i < g_adapters_cap; i++) {
    adapter_slot_t *slot = g_adapters[i];
    if (slot != NULL && slot->closure == closure) {
      if (out_inv != NULL) {
        *out_inv = slot->invoke;
      }
      if (out_closure != NULL) {
        *out_closure = slot->closure;
      }
      return slot;
    }
  }
  return NULL;
}

extern void jni_gil_source_inc(void);
extern void jni_gil_source_dec(void);

static void release_adapter_handle(int64_t handle) {
  void *closure = (void *)(intptr_t)handle;
  adapter_slot_t *removed = NULL;
  int32_t i;
  if (closure == NULL) {
    return;
  }
  pthread_mutex_lock(&g_adapters_lock);
  for (i = 0; i < g_adapters_cap; i++) {
    adapter_slot_t *slot = g_adapters[i];
    if (slot != NULL && slot->closure == closure) {
      removed = slot;
      g_adapters[i] = NULL;
      break;
    }
  }
  pthread_mutex_unlock(&g_adapters_lock);
  if (removed != NULL) {
    void *cl = removed->closure;
    free(removed);
    if (cl != NULL) {
      moonbit_decref(cl);
      g_host_handles -= 1;
      jni_gil_source_dec();
    }
  }
}

int64_t jni_pin_adapter(host_fn invoke, void *closure) {
  adapter_slot_t *node;
  int32_t i;
  int32_t empty = -1;
  if (closure == NULL) {
    return 0;
  }
  node = (adapter_slot_t *)malloc(sizeof(adapter_slot_t));
  if (node == NULL) {
    return 0;
  }
  node->invoke = invoke;
  node->closure = closure;
  moonbit_incref(closure);
  pthread_mutex_lock(&g_adapters_lock);
  for (i = 0; i < g_adapters_cap; i++) {
    if (g_adapters[i] == NULL) {
      empty = i;
      break;
    }
  }
  if (empty < 0) {
    int32_t new_cap = g_adapters_cap == 0 ? 32 : g_adapters_cap * 2;
    adapter_slot_t **next = (adapter_slot_t **)realloc(
        g_adapters, (size_t)new_cap * sizeof(adapter_slot_t *));
    if (next == NULL) {
      pthread_mutex_unlock(&g_adapters_lock);
      moonbit_decref(closure);
      free(node);
      return 0;
    }
    for (i = g_adapters_cap; i < new_cap; i++) {
      next[i] = NULL;
    }
    empty = g_adapters_cap;
    g_adapters = next;
    g_adapters_cap = new_cap;
  }
  g_adapters[empty] = node;
  pthread_mutex_unlock(&g_adapters_lock);
  g_host_handles += 1;
  jni_gil_source_inc();
  return (int64_t)(intptr_t)closure;
}

#ifdef __ANDROID__

#include <android/log.h>
#include "runtime.h"

extern uint64_t jni_object_peer(void *external);
extern void moonbit_init(void);

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

static void ensure_moonbit(void) {
  if (__atomic_load_n(&g_runtime_ready, __ATOMIC_ACQUIRE)) {
    return;
  }
  moonbit_init();
  __atomic_store_n(&g_runtime_ready, 1, __ATOMIC_RELEASE);
}

void jni_bootstrap_from_java(JNIEnv *env, jobject owner) {
  int nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  jni_bind_loader_from_object(env, owner);
  {
    JNI_GIL_HOLD_SCOPE;
    ensure_moonbit();
  }
  if (!nested) {
    jni_entry_exit(env);
  }
}

static void call_app_life(JNIEnv *env, int32_t kind, jobject app_obj,
                          int32_t i0, jobject o0) {
  int nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  jni_bind_loader_from_object(env, o0 != NULL ? o0 : app_obj);
  {
    JNI_GIL_HOLD_SCOPE;
    int32_t prev_kind = g_app_life_kind;
    void *prev_self = g_app_life_self;
    int32_t prev_i0 = g_app_life_i32;
    void *prev_o0 = g_app_life_obj;
    void *promoted = NULL;
    void *po0 = NULL;
    ensure_moonbit();
    g_app_life_kind = kind;
    g_app_life_i32 = i0;
    if (app_obj != NULL) {
      jobject copy = (*env)->NewLocalRef(env, app_obj);
      promoted = jni_promote(env, copy);
    }
    if (o0 != NULL) {
      jobject copy = (*env)->NewLocalRef(env, o0);
      po0 = jni_promote(env, copy);
    }
    g_app_life_self = promoted;
    g_app_life_obj = po0;
    if (g_app_life_invoke != NULL) {
      host_fn inv = g_app_life_invoke;
      void *cl = g_app_life_closure;
      if (cl != NULL) {
        moonbit_incref(cl);
      }
      inv(cl);
      if (cl != NULL) {
        moonbit_decref(cl);
      }
    }
    g_app_life_self = prev_self;
    g_app_life_kind = prev_kind;
    g_app_life_i32 = prev_i0;
    g_app_life_obj = prev_o0;
    if (po0 != NULL) {
      moonbit_decref(po0);
    }
    if (promoted != NULL) {
      moonbit_decref(promoted);
    }
  }
  if (!nested) {
    jni_entry_exit(env);
  }
}

static void Java_nAppAttach(JNIEnv *env, jclass cls, jobject self, jobject base) {
  (void)cls;
  call_app_life(env, 0, self, 0, base);
}

static void Java_nAppCreate(JNIEnv *env, jclass cls, jobject self) {
  (void)cls;
  call_app_life(env, 1, self, 0, NULL);
}

static void Java_nAppTrim(JNIEnv *env, jclass cls, jobject self, jint level) {
  (void)cls;
  call_app_life(env, 2, self, (int32_t)level, NULL);
}

static void Java_nAppLow(JNIEnv *env, jclass cls, jobject self) {
  (void)cls;
  call_app_life(env, 3, self, 0, NULL);
}

static void Java_nAppConfig(JNIEnv *env, jclass cls, jobject self, jobject cfg) {
  (void)cls;
  call_app_life(env, 4, self, 0, cfg);
}

static _Thread_local jobject g_create_bundle;
static void run_state(JNIEnv *env, host_fn invoke, void *closure, jobject bundle);

static jboolean call_life_ex(JNIEnv *env, int32_t kind, jobject activity,
                              int32_t i0, int32_t i1, jobject o0, jobject o1) {
  int nested = jni_in_native();
  jboolean handled = JNI_FALSE;
  if (!nested) {
    jni_env_enter(env);
  }
  {
    JNI_GIL_HOLD_SCOPE;
    int32_t prev_kind = g_life_kind;
    void *prev_self = g_life_self;
    int32_t prev_i0 = g_life_i32[0];
    int32_t prev_i1 = g_life_i32[1];
    int32_t prev_ret = g_life_bool_ret;
    void *prev_o0 = g_life_objs[0];
    void *prev_o1 = g_life_objs[1];
    void *promoted = NULL;
    void *po0 = NULL;
    void *po1 = NULL;
    ensure_moonbit();
    g_life_kind = kind;
    g_life_i32[0] = i0;
    g_life_i32[1] = i1;
    g_life_bool_ret = 0;
    if (activity != NULL) {
      jobject copy = (*env)->NewLocalRef(env, activity);
      promoted = jni_promote(env, copy);
    }
    if (o0 != NULL) {
      jobject copy = (*env)->NewLocalRef(env, o0);
      po0 = jni_promote(env, copy);
    }
    if (o1 != NULL) {
      jobject copy = (*env)->NewLocalRef(env, o1);
      po1 = jni_promote(env, copy);
    }
    g_life_self = promoted;
    g_life_objs[0] = po0;
    g_life_objs[1] = po1;
    if (kind == 0 && g_create_bundle != NULL) {
      run_state(env, g_restore_invoke, g_restore_closure, g_create_bundle);
    }
    if (g_life_invoke != NULL) {
      host_fn inv = g_life_invoke;
      void *cl = g_life_closure;
      if (cl != NULL) {
        moonbit_incref(cl);
      }
      inv(cl);
      if (cl != NULL) {
        moonbit_decref(cl);
      }
    }
    handled = g_life_bool_ret ? JNI_TRUE : JNI_FALSE;
    g_life_self = prev_self;
    g_life_kind = prev_kind;
    g_life_i32[0] = prev_i0;
    g_life_i32[1] = prev_i1;
    g_life_bool_ret = prev_ret;
    g_life_objs[0] = prev_o0;
    g_life_objs[1] = prev_o1;
    if (po1 != NULL) {
      moonbit_decref(po1);
    }
    if (po0 != NULL) {
      moonbit_decref(po0);
    }
    if (promoted != NULL) {
      moonbit_decref(promoted);
    }
  }
  // The life closure is process-scoped. A configuration change destroys this
  // Activity and creates another one; dropping the closure here leaves the
  // new onCreate with nothing to call.
  if (!nested) {
    jni_entry_exit(env);
  }
  return handled;
}

static jfieldID handle_field(JNIEnv *env, jobject obj) {
  jclass cls;
  jfieldID fid;
  if (env == NULL || obj == NULL) {
    return NULL;
  }
  cls = (*env)->GetObjectClass(env, obj);
  if ((*env)->ExceptionCheck(env) || cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    if (cls != NULL) {
      (*env)->DeleteLocalRef(env, cls);
    }
    return NULL;
  }
  fid = (*env)->GetFieldID(env, cls, "handle", "J");
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    fid = NULL;
  }
  (*env)->DeleteLocalRef(env, cls);
  return fid;
}

static jlong load_handle(JNIEnv *env, jobject obj) {
  jfieldID fid = handle_field(env, obj);
  jlong handle = 0;
  if (fid != NULL) {
    handle = (*env)->GetLongField(env, obj, fid);
  }
  if (handle == 0 && g_life_closure != NULL) {
    handle = (jlong)(intptr_t)g_life_closure;
    if (fid != NULL) {
      (*env)->SetLongField(env, obj, fid, handle);
    }
  }
  return handle;
}

static void run_state(JNIEnv *env, host_fn invoke, void *closure, jobject bundle) {
  if (bundle == NULL) {
    return;
  }
  {
    JNI_GIL_HOLD_SCOPE;
    void *prev;
    void *promoted;
    ensure_moonbit();
    if (invoke == NULL) {
      return;
    }
    prev = g_state_bundle;
    promoted = jni_promote(env, (*env)->NewLocalRef(env, bundle));
    g_state_bundle = promoted;
    if (closure != NULL) {
      moonbit_incref(closure);
    }
    invoke(closure);
    if (closure != NULL) {
      moonbit_decref(closure);
    }
    g_state_bundle = prev;
    if (promoted != NULL) {
      moonbit_decref(promoted);
    }
  }
}

static void Java_nCreate(JNIEnv *env, jclass cls, jlong handle, jobject self,
                          jobject bundle) {
  jobject prev_bundle;
  (void)cls;
  (void)handle;
  load_handle(env, self);
  prev_bundle = g_create_bundle;
  g_create_bundle = bundle;
  (void)call_life_ex(env, 0, self, 0, 0, NULL, NULL);
  g_create_bundle = prev_bundle;
}

static void Java_nSave(JNIEnv *env, jclass cls, jlong handle, jobject self,
                       jobject bundle) {
  int nested;
  (void)cls;
  (void)handle;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  {
    JNI_GIL_HOLD_SCOPE;
    ensure_moonbit();
    run_state(env, g_save_invoke, g_save_closure, bundle);
  }
  (void)call_life_ex(env, 8, self, 0, 0, bundle, NULL);
  if (!nested) {
    jni_entry_exit(env);
  }
}

static void Java_nStart(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 1, self, 0, 0, NULL, NULL);
}

static void Java_nResume(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 2, self, 0, 0, NULL, NULL);
}

static void Java_nPause(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 3, self, 0, 0, NULL, NULL);
}

static void Java_nStop(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 4, self, 0, 0, NULL, NULL);
}

static void Java_nDestroy(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  jfieldID fid;
  (void)cls;
  (void)handle;
  (void)call_life_ex(env, 5, self, 0, 0, NULL, NULL);
  fid = handle_field(env, self);
  if (fid != NULL) {
    (*env)->SetLongField(env, self, fid, 0);
  }
}

static void Java_nConfig(JNIEnv *env, jclass cls, jlong handle, jobject self,
                          jobject config) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 6, self, 0, 0, config, NULL);
}

static jboolean Java_nBack(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  return call_life_ex(env, 7, self, 0, 0, NULL, NULL);
}

static void Java_nRestore(JNIEnv *env, jclass cls, jlong handle, jobject self,
                          jobject bundle) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 9, self, 0, 0, bundle, NULL);
}

static void Java_nActivityResult(JNIEnv *env, jclass cls, jlong handle,
                                 jobject self, jint req, jint res,
                                 jobject data) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 10, self, (int32_t)req, (int32_t)res, data, NULL);
}

static void Java_nPermissionsResult(JNIEnv *env, jclass cls, jlong handle,
                                    jobject self, jint req, jobjectArray perms,
                                    jintArray grants) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 11, self, (int32_t)req, 0, perms, grants);
}

static void Java_nNewIntent(JNIEnv *env, jclass cls, jlong handle, jobject self,
                            jobject intent) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 12, self, 0, 0, intent, NULL);
}

static void Java_nWindowFocus(JNIEnv *env, jclass cls, jlong handle,
                               jobject self, jboolean has_focus) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 13, self, has_focus ? 1 : 0, 0, NULL, NULL);
}

static void Java_nTrimMemory(JNIEnv *env, jclass cls, jlong handle,
                             jobject self, jint level) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 14, self, (int32_t)level, 0, NULL, NULL);
}

static jboolean Java_nKeyDown(JNIEnv *env, jclass cls, jlong handle,
                              jobject self, jint key_code, jobject event) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  return call_life_ex(env, 15, self, (int32_t)key_code, 0, event, NULL);
}

static jboolean Java_nKeyUp(JNIEnv *env, jclass cls, jlong handle, jobject self,
                            jint key_code, jobject event) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  return call_life_ex(env, 16, self, (int32_t)key_code, 0, event, NULL);
}

static jboolean Java_nDispatchKeyEvent(JNIEnv *env, jclass cls, jlong handle,
                                       jobject self, jobject event) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  return call_life_ex(env, 17, self, 0, 0, event, NULL);
}

static void Java_nLowMemory(JNIEnv *env, jclass cls, jlong handle,
                            jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 18, self, 0, 0, NULL, NULL);
}

static void Java_nRestart(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  (void)call_life_ex(env, 19, self, 0, 0, NULL, NULL);
}

static jobject g_return_global;

static void host_keep_return(void *value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  if (env != NULL && g_return_global != NULL) {
    (*env)->DeleteGlobalRef(env, g_return_global);
    g_return_global = NULL;
  }
  if (env == NULL || value == NULL) {
    return;
  }
  {
    jobject global = peer(value);
    if (global != NULL) {
      g_return_global = (*env)->NewGlobalRef(env, global);
    }
  }
}

static jobject take_obj(JNIEnv *env) {
  jobject local = NULL;
  if (g_return_global != NULL) {
    local = (*env)->NewLocalRef(env, g_return_global);
    (*env)->DeleteGlobalRef(env, g_return_global);
    g_return_global = NULL;
  }
  return local;
}

static void call_adapter(JNIEnv *env, int64_t handle, int32_t op, int32_t index,
                         jobject convert, jobject parent, int32_t *out_i32,
                         int64_t *out_i64, jobject *out_local) {
  if (out_i32 != NULL) {
    *out_i32 = 0;
  }
  if (out_i64 != NULL) {
    *out_i64 = 0;
  }
  if (out_local != NULL) {
    *out_local = NULL;
  }
  {
    /* Acquire GIL BEFORE locking g_adapters_lock so moonbit_incref(cl) happens
     * atomically under both GIL and g_adapters_lock (strict lock order: GIL ->
     * g_adapters_lock), preventing TOCTOU UAF vs release_adapter_handle. */
    JNI_GIL_HOLD_SCOPE;
    host_fn inv = NULL;
    void *cl = NULL;
    void *a = NULL;
    void *b = NULL;
    int32_t prev_op;
    int32_t prev_index;
    void *prev_a;
    void *prev_b;
    int32_t prev_i32;
    int64_t prev_i64;
    void *prev_obj;
    jobject prev_ret_global;
    ensure_moonbit();
    pthread_mutex_lock(&g_adapters_lock);
    (void)adapter_take_locked(handle, &inv, &cl);
    if (inv != NULL && cl != NULL) {
      moonbit_incref(cl);
    }
    pthread_mutex_unlock(&g_adapters_lock);
    if (inv == NULL || cl == NULL) {
      return;
    }
    if (convert != NULL) {
      a = jni_promote(env, (*env)->NewLocalRef(env, convert));
    }
    if (parent != NULL) {
      b = jni_promote(env, (*env)->NewLocalRef(env, parent));
    }
    prev_op = g_adapter_op;
    prev_index = g_adapter_index;
    prev_a = g_adapter_args[0];
    prev_b = g_adapter_args[1];
    prev_i32 = g_adapter_i32;
    prev_i64 = g_adapter_i64;
    prev_obj = g_adapter_obj;
    prev_ret_global = g_return_global;
    g_adapter_op = op;
    g_adapter_index = index;
    g_adapter_args[0] = a;
    g_adapter_args[1] = b;
    g_adapter_i32 = 0;
    g_adapter_i64 = 0;
    g_adapter_obj = NULL;
    g_return_global = NULL;
    inv(cl);
    if (out_i32 != NULL) {
      *out_i32 = g_adapter_i32;
    }
    if (out_i64 != NULL) {
      *out_i64 = g_adapter_i64;
    }
    if (out_local != NULL) {
      *out_local = take_obj(env);
    } else if (g_return_global != NULL) {
      (*env)->DeleteGlobalRef(env, g_return_global);
      g_return_global = NULL;
    }
    g_adapter_op = prev_op;
    g_adapter_index = prev_index;
    g_adapter_args[0] = prev_a;
    g_adapter_args[1] = prev_b;
    g_adapter_i32 = prev_i32;
    g_adapter_i64 = prev_i64;
    g_adapter_obj = prev_obj;
    g_return_global = prev_ret_global;
    if (a != NULL) {
      moonbit_decref(a);
    }
    if (b != NULL) {
      moonbit_decref(b);
    }
    moonbit_decref(cl);
  }
}

static jint Java_nCount(JNIEnv *env, jclass cls, jlong handle) {
  int nested;
  int32_t count = 0;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 0, 0, NULL, NULL, &count, NULL, NULL);
  if (!nested) {
    jni_entry_exit(env);
  }
  return (jint)count;
}

static jobject Java_nItem(JNIEnv *env, jclass cls, jlong handle, jint index) {
  int nested;
  jobject local = NULL;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 1, index, NULL, NULL, NULL, NULL, &local);
  if (!nested) {
    jni_entry_exit(env);
  }
  return local;
}

static jlong Java_nItemId(JNIEnv *env, jclass cls, jlong handle, jint index) {
  int nested;
  int64_t id = 0;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 2, index, NULL, NULL, NULL, &id, NULL);
  if (!nested) {
    jni_entry_exit(env);
  }
  return (jlong)id;
}

static jobject Java_nView(JNIEnv *env, jclass cls, jlong handle, jint index,
                           jobject convert, jobject parent) {
  int nested;
  jobject local = NULL;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 3, index, convert, parent, NULL, NULL, &local);
  if (!nested) {
    jni_entry_exit(env);
  }
  return local;
}

static jint Java_plain(JNIEnv *env, jclass cls) {
  (void)env;
  (void)cls;
  return 7;
}

static jint Java_fast(JNIEnv *env, jclass cls) {
  (void)env;
  (void)cls;
  return 7;
}

static int add_natives(JNIEnv *env, const char *slash, JNINativeMethod *methods,
                       int n) {
  jclass cls;
  cls = jni_find_class_any(env, slash);
  if (cls == NULL) {
    return 0;
  }
  if ((*env)->RegisterNatives(env, cls, methods, n) != 0) {
    (*env)->ExceptionClear(env);
    (*env)->DeleteLocalRef(env, cls);
    return 0;
  }
  (*env)->DeleteLocalRef(env, cls);
  return 1;
}

static pthread_mutex_t g_bundle_mu = PTHREAD_MUTEX_INITIALIZER;
static jclass g_bundle_cls;
static jmethodID g_bundle_put_string;
static jmethodID g_bundle_has;
static jmethodID g_bundle_get_string;
static jmethodID g_bundle_put_int;
static jmethodID g_bundle_get_int;
static jmethodID g_bundle_put_bool;
static jmethodID g_bundle_get_bool;
static jmethodID g_bundle_put_double;
static jmethodID g_bundle_get_double;

/* Must be called with GIL released (or on an attached thread outside MoonBit RC). */
static int bundle_ensure(JNIEnv *env, jobject bundle) {
  jclass cls;
  jclass global_cls;
  jmethodID put_s, has, get_s, put_i, get_i, put_b, get_b, put_d, get_d;
  if (bundle == NULL) {
    return 0;
  }
  if (__atomic_load_n(&g_bundle_cls, __ATOMIC_ACQUIRE) != NULL) {
    return 1;
  }
  cls = (*env)->GetObjectClass(env, bundle);
  if (cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    return 0;
  }
  put_s = (*env)->GetMethodID(env, cls, "putString",
                              "(Ljava/lang/String;Ljava/lang/String;)V");
  has = (*env)->GetMethodID(env, cls, "containsKey", "(Ljava/lang/String;)Z");
  get_s = (*env)->GetMethodID(env, cls, "getString",
                              "(Ljava/lang/String;)Ljava/lang/String;");
  put_i = (*env)->GetMethodID(env, cls, "putInt", "(Ljava/lang/String;I)V");
  get_i = (*env)->GetMethodID(env, cls, "getInt", "(Ljava/lang/String;)I");
  put_b = (*env)->GetMethodID(env, cls, "putBoolean", "(Ljava/lang/String;Z)V");
  get_b = (*env)->GetMethodID(env, cls, "getBoolean", "(Ljava/lang/String;)Z");
  put_d = (*env)->GetMethodID(env, cls, "putDouble", "(Ljava/lang/String;D)V");
  get_d = (*env)->GetMethodID(env, cls, "getDouble", "(Ljava/lang/String;)D");
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
  global_cls = (jclass)(*env)->NewGlobalRef(env, cls);
  (*env)->DeleteLocalRef(env, cls);
  if (global_cls == NULL) {
    return 0;
  }
  pthread_mutex_lock(&g_bundle_mu);
  if (__atomic_load_n(&g_bundle_cls, __ATOMIC_RELAXED) == NULL) {
    g_bundle_put_string = put_s;
    g_bundle_has = has;
    g_bundle_get_string = get_s;
    g_bundle_put_int = put_i;
    g_bundle_get_int = get_i;
    g_bundle_put_bool = put_b;
    g_bundle_get_bool = get_b;
    g_bundle_put_double = put_d;
    g_bundle_get_double = get_d;
    __atomic_store_n(&g_bundle_cls, global_cls, __ATOMIC_RELEASE);
    global_cls = NULL;
  }
  pthread_mutex_unlock(&g_bundle_mu);
  if (global_cls != NULL) {
    (*env)->DeleteGlobalRef(env, global_cls);
  }
  return 1;
}

static jstring bundle_key(JNIEnv *env, moonbit_string_t key) {
  jsize n;
  if (key == NULL) {
    return NULL;
  }
  n = (jsize)Moonbit_array_length(key);
  return (*env)->NewString(env, key, n);
}

void jni_bundle_put_string(void *bundle, moonbit_string_t key, moonbit_string_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jstring v;
  if (env == NULL || bundle == NULL || key == NULL) {
    return;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return;
  }
  k = bundle_key(env, key);
  v = value != NULL ? bundle_key(env, value) : NULL;
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_put_string != NULL && k != NULL) {
      (*env)->CallVoidMethod(env, bobj, g_bundle_put_string, k, v);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if (v != NULL) {
    (*env)->DeleteLocalRef(env, v);
  }
}

int32_t jni_bundle_has(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jboolean has = JNI_FALSE;
  if (env == NULL || bundle == NULL || key == NULL) {
    return 0;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return 0;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_has != NULL && k != NULL) {
      has = (*env)->CallBooleanMethod(env, bobj, g_bundle_has, k);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      has = JNI_FALSE;
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  return has ? 1 : 0;
}

moonbit_string_t jni_bundle_get_string(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jstring value = NULL;
  moonbit_string_t out;
  jsize n = 0;
  int failed = 0;
  if (env == NULL || bundle == NULL || key == NULL) {
    return moonbit_make_string(0, 0);
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return moonbit_make_string(0, 0);
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_get_string != NULL && k != NULL) {
      value = (jstring)(*env)->CallObjectMethod(env, bobj, g_bundle_get_string, k);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      if (value != NULL) {
        (*env)->DeleteLocalRef(env, value);
        value = NULL;
      }
      failed = 1;
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if (failed || value == NULL) {
    return moonbit_make_string(0, 0);
  }
  {
    JNI_GIL_LEAF_SCOPE;
    n = (*env)->GetStringLength(env, value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      failed = 1;
    }
  }
  if (failed || n <= 0) {
    (*env)->DeleteLocalRef(env, value);
    return moonbit_make_string(0, 0);
  }
  out = moonbit_make_string(n, 0);
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetStringRegion(env, value, 0, n, out);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      failed = 1;
    }
  }
  (*env)->DeleteLocalRef(env, value);
  if (failed) {
    moonbit_decref(out);
    return moonbit_make_string(0, 0);
  }
  return out;
}

void jni_bundle_put_int(void *bundle, moonbit_string_t key, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  if (env == NULL || bundle == NULL || key == NULL) {
    return;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_put_int != NULL && k != NULL) {
      (*env)->CallVoidMethod(env, bobj, g_bundle_put_int, k, value);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
}

int32_t jni_bundle_get_int(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jint value = 0;
  if (env == NULL || bundle == NULL || key == NULL) {
    return 0;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return 0;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_get_int != NULL && k != NULL) {
      value = (*env)->CallIntMethod(env, bobj, g_bundle_get_int, k);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      value = 0;
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  return value;
}

void jni_bundle_put_bool(void *bundle, moonbit_string_t key, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  if (env == NULL || bundle == NULL || key == NULL) {
    return;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_put_bool != NULL && k != NULL) {
      (*env)->CallVoidMethod(env, bobj, g_bundle_put_bool, k,
                             value ? JNI_TRUE : JNI_FALSE);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
}

int32_t jni_bundle_get_bool(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jboolean value = JNI_FALSE;
  if (env == NULL || bundle == NULL || key == NULL) {
    return 0;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return 0;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_get_bool != NULL && k != NULL) {
      value = (*env)->CallBooleanMethod(env, bobj, g_bundle_get_bool, k);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      value = JNI_FALSE;
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  return value ? 1 : 0;
}

void jni_bundle_put_double(void *bundle, moonbit_string_t key, double value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  if (env == NULL || bundle == NULL || key == NULL) {
    return;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_put_double != NULL && k != NULL) {
      (*env)->CallVoidMethod(env, bobj, g_bundle_put_double, k, value);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
}

double jni_bundle_get_double(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject bobj;
  jstring k;
  jdouble value = 0;
  if (env == NULL || bundle == NULL || key == NULL) {
    return 0;
  }
  bobj = peer(bundle);
  if (bobj == NULL) {
    return 0;
  }
  k = bundle_key(env, key);
  {
    JNI_GIL_RELEASE_SCOPE;
    if (bundle_ensure(env, bobj) && g_bundle_get_double != NULL && k != NULL) {
      value = (*env)->CallDoubleMethod(env, bobj, g_bundle_get_double, k);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      value = 0;
    }
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  return value;
}

void jni_register_host(JNIEnv *env) {
  JNINativeMethod life[20];
  JNINativeMethod adapt[4];
  JNINativeMethod bench[2];
  life[0].name = "nCreate";
  life[0].signature = "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V";
  life[0].fnPtr = (void *)Java_nCreate;
  life[1].name = "nStart";
  life[1].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[1].fnPtr = (void *)Java_nStart;
  life[2].name = "nResume";
  life[2].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[2].fnPtr = (void *)Java_nResume;
  life[3].name = "nPause";
  life[3].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[3].fnPtr = (void *)Java_nPause;
  life[4].name = "nStop";
  life[4].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[4].fnPtr = (void *)Java_nStop;
  life[5].name = "nDestroy";
  life[5].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[5].fnPtr = (void *)Java_nDestroy;
  life[6].name = "nConfig";
  life[6].signature =
      "(JLmbt/runtime/MbtActivity;Landroid/content/res/Configuration;)V";
  life[6].fnPtr = (void *)Java_nConfig;
  life[7].name = "nBack";
  life[7].signature = "(JLmbt/runtime/MbtActivity;)Z";
  life[7].fnPtr = (void *)Java_nBack;
  life[8].name = "nSave";
  life[8].signature = "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V";
  life[8].fnPtr = (void *)Java_nSave;
  life[9].name = "nRestore";
  life[9].signature = "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V";
  life[9].fnPtr = (void *)Java_nRestore;
  life[10].name = "nActivityResult";
  life[10].signature = "(JLmbt/runtime/MbtActivity;IILandroid/content/Intent;)V";
  life[10].fnPtr = (void *)Java_nActivityResult;
  life[11].name = "nPermissionsResult";
  life[11].signature = "(JLmbt/runtime/MbtActivity;I[Ljava/lang/String;[I)V";
  life[11].fnPtr = (void *)Java_nPermissionsResult;
  life[12].name = "nNewIntent";
  life[12].signature = "(JLmbt/runtime/MbtActivity;Landroid/content/Intent;)V";
  life[12].fnPtr = (void *)Java_nNewIntent;
  life[13].name = "nWindowFocus";
  life[13].signature = "(JLmbt/runtime/MbtActivity;Z)V";
  life[13].fnPtr = (void *)Java_nWindowFocus;
  life[14].name = "nTrimMemory";
  life[14].signature = "(JLmbt/runtime/MbtActivity;I)V";
  life[14].fnPtr = (void *)Java_nTrimMemory;
  life[15].name = "nKeyDown";
  life[15].signature = "(JLmbt/runtime/MbtActivity;ILandroid/view/KeyEvent;)Z";
  life[15].fnPtr = (void *)Java_nKeyDown;
  life[16].name = "nKeyUp";
  life[16].signature = "(JLmbt/runtime/MbtActivity;ILandroid/view/KeyEvent;)Z";
  life[16].fnPtr = (void *)Java_nKeyUp;
  life[17].name = "nDispatchKeyEvent";
  life[17].signature = "(JLmbt/runtime/MbtActivity;Landroid/view/KeyEvent;)Z";
  life[17].fnPtr = (void *)Java_nDispatchKeyEvent;
  life[18].name = "nLowMemory";
  life[18].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[18].fnPtr = (void *)Java_nLowMemory;
  life[19].name = "nRestart";
  life[19].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[19].fnPtr = (void *)Java_nRestart;
  add_natives(env, "mbt/runtime/MbtActivity", life, 20);
  adapt[0].name = "nCount";
  adapt[0].signature = "(J)I";
  adapt[0].fnPtr = (void *)Java_nCount;
  adapt[1].name = "nItem";
  adapt[1].signature = "(JI)Ljava/lang/Object;";
  adapt[1].fnPtr = (void *)Java_nItem;
  adapt[2].name = "nItemId";
  adapt[2].signature = "(JI)J";
  adapt[2].fnPtr = (void *)Java_nItemId;
  adapt[3].name = "nView";
  adapt[3].signature =
      "(JILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;";
  adapt[3].fnPtr = (void *)Java_nView;
  add_natives(env, "mbt/runtime/MbtAdapter", adapt, 4);
  bench[0].name = "plain";
  bench[0].signature = "()I";
  bench[0].fnPtr = (void *)Java_plain;
  bench[1].name = "fast";
  bench[1].signature = "()I";
  bench[1].fnPtr = (void *)Java_fast;
  add_natives(env, "mbt/runtime/MbtBench", bench, 2);
  {
    JNINativeMethod app[5];
    app[0].name = "nAppAttach";
    app[0].signature = "(Lmbt/runtime/MbtApplication;Landroid/content/Context;)V";
    app[0].fnPtr = (void *)Java_nAppAttach;
    app[1].name = "nAppCreate";
    app[1].signature = "(Lmbt/runtime/MbtApplication;)V";
    app[1].fnPtr = (void *)Java_nAppCreate;
    app[2].name = "nAppTrim";
    app[2].signature = "(Lmbt/runtime/MbtApplication;I)V";
    app[2].fnPtr = (void *)Java_nAppTrim;
    app[3].name = "nAppLow";
    app[3].signature = "(Lmbt/runtime/MbtApplication;)V";
    app[3].fnPtr = (void *)Java_nAppLow;
    app[4].name = "nAppConfig";
    app[4].signature = "(Lmbt/runtime/MbtApplication;Landroid/content/res/Configuration;)V";
    app[4].fnPtr = (void *)Java_nAppConfig;
    add_natives(env, "mbt/runtime/MbtApplication", app, 5);
  }
}

void *jni_new_adapter(int64_t handle) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass cls;
  jmethodID init;
  jobject obj = NULL;
  void *promoted;
  if (env == NULL || handle == 0) {
    release_adapter_handle(handle);
    return NULL;
  }
  cls = jni_find_class_any(env, "mbt/runtime/MbtAdapter");
  if (cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    release_adapter_handle(handle);
    return NULL;
  }
  init = (*env)->GetMethodID(env, cls, "<init>", "(J)V");
  if ((*env)->ExceptionCheck(env) || init == NULL) {
    jni_capture_exception(env);
    (*env)->DeleteLocalRef(env, cls);
    release_adapter_handle(handle);
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    obj = (*env)->NewObject(env, cls, init, (jlong)handle);
    if ((*env)->ExceptionCheck(env) || obj == NULL) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
        obj = NULL;
      }
      jni_capture_exception(env);
    }
  }
  (*env)->DeleteLocalRef(env, cls);
  if (obj == NULL) {
    release_adapter_handle(handle);
    return NULL;
  }
  promoted = jni_promote(env, obj);
  if (promoted == NULL) {
    release_adapter_handle(handle);
  }
  return promoted;
}

void jni_release_adapter(void *adapter) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jfieldID fid;
  jlong handle = 0;
  if (env != NULL && adapter != NULL) {
    jobject obj = peer(adapter);
    if (obj != NULL) {
      fid = handle_field(env, obj);
      if (fid != NULL) {
        handle = (*env)->GetLongField(env, obj, fid);
        if ((*env)->ExceptionCheck(env)) {
          (*env)->ExceptionClear(env);
          handle = 0;
        } else {
          (*env)->SetLongField(env, obj, fid, 0);
          if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
          }
        }
      }
    }
  }
  release_adapter_handle(handle);
}

#else

void jni_register_host(void *env) { (void)env; }

void jni_bootstrap_from_java(void *env, void *owner) {
  (void)env;
  (void)owner;
}

void *jni_new_adapter(int64_t handle) {
  release_adapter_handle(handle);
  return NULL;
}

void jni_release_adapter(void *adapter) { (void)adapter; }

void jni_bundle_put_string(void *bundle, void *key, void *value) {
  (void)bundle;
  (void)key;
  (void)value;
}
int32_t jni_bundle_has(void *bundle, void *key) {
  (void)bundle;
  (void)key;
  return 0;
}
void *jni_bundle_get_string(void *bundle, void *key) {
  (void)bundle;
  (void)key;
  return moonbit_make_string(0, 0);
}
void jni_bundle_put_int(void *bundle, void *key, int32_t value) {
  (void)bundle;
  (void)key;
  (void)value;
}
int32_t jni_bundle_get_int(void *bundle, void *key) {
  (void)bundle;
  (void)key;
  return 0;
}
void jni_bundle_put_bool(void *bundle, void *key, int32_t value) {
  (void)bundle;
  (void)key;
  (void)value;
}
int32_t jni_bundle_get_bool(void *bundle, void *key) {
  (void)bundle;
  (void)key;
  return 0;
}
void jni_bundle_put_double(void *bundle, void *key, double value) {
  (void)bundle;
  (void)key;
  (void)value;
}
double jni_bundle_get_double(void *bundle, void *key) {
  (void)bundle;
  (void)key;
  return 0;
}

static void host_keep_return(void *value) { (void)value; }

#endif
