#include <stdint.h>
#include <stdlib.h>

#include "moonbit.h"

typedef void (*host_fn)(void *closure);

static host_fn g_life_invoke;
static void *g_life_closure;
static int32_t g_life_kind;
static void *g_life_self;
static int32_t g_host_handles;
static int g_runtime_ready;

#define ADAPTER_CAP 32

typedef struct {
  host_fn invoke;
  void *closure;
} adapter_slot_t;

static adapter_slot_t g_adapters[ADAPTER_CAP];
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

void jni_set_state_hooks(host_fn save_invoke, void *save_closure,
                         host_fn restore_invoke, void *restore_closure) {
  if (g_save_closure != NULL) {
    moonbit_decref(g_save_closure);
    g_host_handles -= 1;
  }
  if (g_restore_closure != NULL) {
    moonbit_decref(g_restore_closure);
    g_host_handles -= 1;
  }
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
}

void *jni_state_bundle(void) {
  if (g_state_bundle != NULL) {
    moonbit_incref(g_state_bundle);
  }
  return g_state_bundle;
}

void jni_mark_runtime_ready(void) { g_runtime_ready = 1; }

int32_t jni_host_handles(void) { return g_host_handles; }

int32_t jni_life_kind(void) { return g_life_kind; }

void *jni_life_self(void) {
  if (g_life_self != NULL) {
    moonbit_incref(g_life_self);
  }
  return g_life_self;
}

void jni_set_life(host_fn invoke, void *closure) {
  if (g_life_closure != NULL) {
    moonbit_decref(g_life_closure);
    g_host_handles -= 1;
  }
  if (closure != NULL) {
    moonbit_incref(closure);
    g_host_handles += 1;
  }
  g_life_invoke = invoke;
  g_life_closure = closure;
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

static adapter_slot_t *adapter_at(int64_t handle) {
  void *closure = (void *)(intptr_t)handle;
  int i;
  if (closure == NULL) {
    return NULL;
  }
  for (i = 0; i < ADAPTER_CAP; i++) {
    if (g_adapters[i].closure == closure) {
      return &g_adapters[i];
    }
  }
  return NULL;
}

extern void jni_gil_source_inc(void);
extern void jni_gil_source_dec(void);

static void release_adapter_handle(int64_t handle) {
  adapter_slot_t *slot = adapter_at(handle);
  if (slot == NULL) {
    return;
  }
  if (slot->closure != NULL) {
    moonbit_decref(slot->closure);
    g_host_handles -= 1;
    jni_gil_source_dec();
  }
  slot->closure = NULL;
  slot->invoke = NULL;
}

int64_t jni_pin_adapter(host_fn invoke, void *closure) {
  int i;
  if (closure == NULL) {
    return 0;
  }
  for (i = 0; i < ADAPTER_CAP; i++) {
    if (g_adapters[i].closure == NULL) {
      moonbit_incref(closure);
      g_host_handles += 1;
      g_adapters[i].invoke = invoke;
      g_adapters[i].closure = closure;
      jni_gil_source_inc();
      return (int64_t)(intptr_t)closure;
    }
  }
  return 0;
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
  if (g_runtime_ready) {
    return;
  }
  moonbit_init();
  g_runtime_ready = 1;
}

static jobject g_create_bundle;
static void run_state(JNIEnv *env, host_fn invoke, void *closure, jobject bundle);

static void call_life(JNIEnv *env, int32_t kind, jobject activity) {
  int nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  ensure_moonbit();
  {
    JNI_GIL_HOLD_SCOPE;
    int32_t prev_kind = g_life_kind;
    void *prev_self = g_life_self;
    void *promoted = NULL;
    g_life_kind = kind;
    if (activity != NULL) {
      jobject copy = (*env)->NewLocalRef(env, activity);
      promoted = jni_promote(env, copy);
    }
    g_life_self = promoted;
    if (kind == 0 && g_create_bundle != NULL) {
      run_state(env, g_restore_invoke, g_restore_closure, g_create_bundle);
    }
    if (g_life_invoke != NULL) {
      g_life_invoke(g_life_closure);
    }
    g_life_self = prev_self;
    g_life_kind = prev_kind;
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
}

static jfieldID handle_field(JNIEnv *env, jobject obj) {
  jclass cls = (*env)->GetObjectClass(env, obj);
  jfieldID fid = (*env)->GetFieldID(env, cls, "handle", "J");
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
  if (invoke == NULL || bundle == NULL) {
    return;
  }
  {
    JNI_GIL_HOLD_SCOPE;
    void *prev = g_state_bundle;
    void *promoted = jni_promote(env, (*env)->NewLocalRef(env, bundle));
    g_state_bundle = promoted;
    invoke(closure);
    g_state_bundle = prev;
    if (promoted != NULL) {
      moonbit_decref(promoted);
    }
  }
}

static void Java_nCreate(JNIEnv *env, jclass cls, jlong handle, jobject self,
                          jobject bundle) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  g_create_bundle = bundle;
  call_life(env, 0, self);
  g_create_bundle = NULL;
}

static void Java_nSave(JNIEnv *env, jclass cls, jlong handle, jobject self,
                       jobject bundle) {
  int nested;
  (void)cls;
  (void)handle;
  (void)self;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  ensure_moonbit();
  run_state(env, g_save_invoke, g_save_closure, bundle);
  if (!nested) {
    jni_entry_exit(env);
  }
}

static void Java_nStart(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  call_life(env, 1, self);
}

static void Java_nResume(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  call_life(env, 2, self);
}

static void Java_nPause(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  call_life(env, 3, self);
}

static void Java_nStop(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  call_life(env, 4, self);
}

static void Java_nDestroy(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  jfieldID fid;
  (void)cls;
  (void)handle;
  call_life(env, 5, self);
  fid = handle_field(env, self);
  if (fid != NULL) {
    (*env)->SetLongField(env, self, fid, 0);
  }
}

static void Java_nConfig(JNIEnv *env, jclass cls, jlong handle, jobject self,
                          jobject config) {
  (void)cls;
  (void)handle;
  (void)config;
  load_handle(env, self);
  call_life(env, 6, self);
}

static void Java_nBack(JNIEnv *env, jclass cls, jlong handle, jobject self) {
  (void)cls;
  (void)handle;
  load_handle(env, self);
  call_life(env, 7, self);
}

static void call_adapter(JNIEnv *env, int64_t handle, int32_t op, int32_t index,
                         jobject convert, jobject parent) {
  adapter_slot_t *slot = adapter_at(handle);
  if (slot == NULL || slot->invoke == NULL) {
    g_adapter_i32 = 0;
    g_adapter_i64 = 0;
    g_adapter_obj = NULL;
    return;
  }
  {
    JNI_GIL_HOLD_SCOPE;
    void *a = NULL;
    void *b = NULL;
    void *prev_a = g_adapter_args[0];
    void *prev_b = g_adapter_args[1];
    if (convert != NULL) {
      a = jni_promote(env, (*env)->NewLocalRef(env, convert));
    }
    if (parent != NULL) {
      b = jni_promote(env, (*env)->NewLocalRef(env, parent));
    }
    g_adapter_op = op;
    g_adapter_index = index;
    g_adapter_args[0] = a;
    g_adapter_args[1] = b;
    g_adapter_i32 = 0;
    g_adapter_i64 = 0;
    g_adapter_obj = NULL;
    slot->invoke(slot->closure);
    g_adapter_args[0] = prev_a;
    g_adapter_args[1] = prev_b;
    if (a != NULL) {
      moonbit_decref(a);
    }
    if (b != NULL) {
      moonbit_decref(b);
    }
  }
}

static jint Java_nCount(JNIEnv *env, jclass cls, jlong handle) {
  int nested;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 0, 0, NULL, NULL);
  if (!nested) {
    jni_entry_exit(env);
  }
  return g_adapter_i32;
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

static jobject Java_nItem(JNIEnv *env, jclass cls, jlong handle, jint index) {
  int nested;
  jobject local;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 1, index, NULL, NULL);
  local = take_obj(env);
  if (!nested) {
    jni_entry_exit(env);
  }
  return local;
}

static jlong Java_nItemId(JNIEnv *env, jclass cls, jlong handle, jint index) {
  int nested;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 2, index, NULL, NULL);
  if (!nested) {
    jni_entry_exit(env);
  }
  return g_adapter_i64;
}

static jobject Java_nView(JNIEnv *env, jclass cls, jlong handle, jint index,
                           jobject convert, jobject parent) {
  int nested;
  jobject local;
  (void)cls;
  nested = jni_in_native();
  if (!nested) {
    jni_env_enter(env);
  }
  call_adapter(env, handle, 3, index, convert, parent);
  local = take_obj(env);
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

static int add_natives(JNIEnv *env, const char *slash, const char *dotted,
                        JNINativeMethod *methods, int n) {
  jclass cls;
  jobject loader;
  (void)dotted;
  cls = (*env)->FindClass(env, slash);
  if (cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    loader = (jobject)jni_app_loader();
    if (loader == NULL) {
      return 0;
    }
    {
      jclass loader_cls = (*env)->GetObjectClass(env, loader);
      jmethodID mid = (*env)->GetMethodID(
          env, loader_cls, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
      jstring name = (*env)->NewStringUTF(env, dotted);
      cls = (jclass)(*env)->CallObjectMethod(env, loader, mid, name);
      (*env)->DeleteLocalRef(env, name);
      (*env)->DeleteLocalRef(env, loader_cls);
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return 0;
      }
    }
  }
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

static int bundle_ensure(JNIEnv *env, jobject bundle) {
  jclass cls;
  if (g_bundle_cls != NULL) {
    return 1;
  }
  cls = (*env)->GetObjectClass(env, bundle);
  if (cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    return 0;
  }
  g_bundle_put_string = (*env)->GetMethodID(env, cls, "putString",
                                            "(Ljava/lang/String;Ljava/lang/String;)V");
  g_bundle_has = (*env)->GetMethodID(env, cls, "containsKey", "(Ljava/lang/String;)Z");
  g_bundle_get_string = (*env)->GetMethodID(env, cls, "getString",
                                            "(Ljava/lang/String;)Ljava/lang/String;");
  g_bundle_put_int = (*env)->GetMethodID(env, cls, "putInt", "(Ljava/lang/String;I)V");
  g_bundle_get_int = (*env)->GetMethodID(env, cls, "getInt", "(Ljava/lang/String;)I");
  g_bundle_put_bool = (*env)->GetMethodID(env, cls, "putBoolean", "(Ljava/lang/String;Z)V");
  g_bundle_get_bool = (*env)->GetMethodID(env, cls, "getBoolean", "(Ljava/lang/String;)Z");
  g_bundle_put_double = (*env)->GetMethodID(env, cls, "putDouble", "(Ljava/lang/String;D)V");
  g_bundle_get_double = (*env)->GetMethodID(env, cls, "getDouble", "(Ljava/lang/String;)D");
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
  g_bundle_cls = (jclass)(*env)->NewGlobalRef(env, cls);
  (*env)->DeleteLocalRef(env, cls);
  return g_bundle_cls != NULL;
}

static jstring bundle_key(JNIEnv *env, moonbit_string_t key) {
  jsize n = (jsize)Moonbit_array_length(key);
  return (*env)->NewString(env, key, n);
}

void jni_bundle_put_string(void *bundle, moonbit_string_t key, moonbit_string_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jstring v;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return;
  }
  k = bundle_key(env, key);
  v = bundle_key(env, value);
  if (g_bundle_put_string != NULL && k != NULL) {
    (*env)->CallVoidMethod(env, peer(bundle), g_bundle_put_string, k, v);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if (v != NULL) {
    (*env)->DeleteLocalRef(env, v);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
}

int32_t jni_bundle_has(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jboolean has = JNI_FALSE;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return 0;
  }
  k = bundle_key(env, key);
  if (g_bundle_has != NULL && k != NULL) {
    has = (*env)->CallBooleanMethod(env, peer(bundle), g_bundle_has, k);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    return 0;
  }
  return has ? 1 : 0;
}

moonbit_string_t jni_bundle_get_string(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jstring value;
  moonbit_string_t out;
  jsize n;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return moonbit_make_string(0, 0);
  }
  k = bundle_key(env, key);
  value = NULL;
  if (g_bundle_get_string != NULL && k != NULL) {
    value = (jstring)(*env)->CallObjectMethod(env, peer(bundle), g_bundle_get_string, k);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    if (value != NULL) {
      (*env)->DeleteLocalRef(env, value);
    }
    return moonbit_make_string(0, 0);
  }
  if (value == NULL) {
    return moonbit_make_string(0, 0);
  }
  n = (*env)->GetStringLength(env, value);
  out = moonbit_make_string(n, 0);
  if (n > 0) {
    (*env)->GetStringRegion(env, value, 0, n, out);
  }
  (*env)->DeleteLocalRef(env, value);
  return out;
}

void jni_bundle_put_int(void *bundle, moonbit_string_t key, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return;
  }
  k = bundle_key(env, key);
  if (g_bundle_put_int != NULL && k != NULL) {
    (*env)->CallVoidMethod(env, peer(bundle), g_bundle_put_int, k, value);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
}

int32_t jni_bundle_get_int(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jint value = 0;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return 0;
  }
  k = bundle_key(env, key);
  if (g_bundle_get_int != NULL && k != NULL) {
    value = (*env)->CallIntMethod(env, peer(bundle), g_bundle_get_int, k);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    return 0;
  }
  return value;
}

void jni_bundle_put_bool(void *bundle, moonbit_string_t key, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return;
  }
  k = bundle_key(env, key);
  if (g_bundle_put_bool != NULL && k != NULL) {
    (*env)->CallVoidMethod(env, peer(bundle), g_bundle_put_bool, k,
                           value ? JNI_TRUE : JNI_FALSE);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
}

int32_t jni_bundle_get_bool(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jboolean value = JNI_FALSE;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return 0;
  }
  k = bundle_key(env, key);
  if (g_bundle_get_bool != NULL && k != NULL) {
    value = (*env)->CallBooleanMethod(env, peer(bundle), g_bundle_get_bool, k);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    return 0;
  }
  return value ? 1 : 0;
}

void jni_bundle_put_double(void *bundle, moonbit_string_t key, double value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return;
  }
  k = bundle_key(env, key);
  if (g_bundle_put_double != NULL && k != NULL) {
    (*env)->CallVoidMethod(env, peer(bundle), g_bundle_put_double, k, value);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
}

double jni_bundle_get_double(void *bundle, moonbit_string_t key) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jstring k;
  jdouble value = 0;
  if (env == NULL || bundle == NULL || !bundle_ensure(env, peer(bundle))) {
    return 0;
  }
  k = bundle_key(env, key);
  if (g_bundle_get_double != NULL && k != NULL) {
    value = (*env)->CallDoubleMethod(env, peer(bundle), g_bundle_get_double, k);
  }
  if (k != NULL) {
    (*env)->DeleteLocalRef(env, k);
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    return 0;
  }
  return value;
}

void jni_register_host(JNIEnv *env) {
  JNINativeMethod life[9];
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
  life[7].signature = "(JLmbt/runtime/MbtActivity;)V";
  life[7].fnPtr = (void *)Java_nBack;
  life[8].name = "nSave";
  life[8].signature = "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V";
  life[8].fnPtr = (void *)Java_nSave;
  add_natives(env, "mbt/runtime/MbtActivity", "mbt.runtime.MbtActivity", life, 9);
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
  add_natives(env, "mbt/runtime/MbtAdapter", "mbt.runtime.MbtAdapter", adapt, 4);
  bench[0].name = "plain";
  bench[0].signature = "()I";
  bench[0].fnPtr = (void *)Java_plain;
  bench[1].name = "fast";
  bench[1].signature = "()I";
  bench[1].fnPtr = (void *)Java_fast;
  add_natives(env, "mbt/runtime/MbtBench", "mbt.runtime.MbtBench", bench, 2);
}

void *jni_new_adapter(int64_t handle) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass cls;
  jmethodID init;
  jobject obj;
  if (env == NULL) {
    return NULL;
  }
  cls = (*env)->FindClass(env, "mbt/runtime/MbtAdapter");
  if (cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    return NULL;
  }
  init = (*env)->GetMethodID(env, cls, "<init>", "(J)V");
  {
    JNI_GIL_RELEASE_SCOPE;
    obj = (*env)->NewObject(env, cls, init, (jlong)handle);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      (*env)->DeleteLocalRef(env, cls);
      return NULL;
    }
  }
  (*env)->DeleteLocalRef(env, cls);
  return jni_promote(env, obj);
}

void jni_release_adapter(void *adapter) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jfieldID fid;
  jlong handle = 0;
  if (env != NULL && adapter != NULL) {
    fid = handle_field(env, peer(adapter));
    if (fid != NULL) {
      handle = (*env)->GetLongField(env, peer(adapter), fid);
      (*env)->SetLongField(env, peer(adapter), fid, 0);
    }
  }
  release_adapter_handle(handle);
}

#else

void jni_register_host(void *env) { (void)env; }

void *jni_new_adapter(int64_t handle) {
  (void)handle;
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
