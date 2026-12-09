#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "moonbit.h"
#include "jni_common.h"

typedef void *(*jni_invoke_fn)(void *closure, uint16_t *name, int64_t *packed);
typedef int32_t (*jni_fast_fn)(
    void *closure, uint16_t *name, int64_t self_bits, int64_t obj0_bits,
    int32_t a0, int32_t a1, int32_t a2, int32_t a3, int32_t a4);
typedef void (*jni_fire_fn)(void *closure);

typedef struct {
  jni_invoke_fn invoke;
  void *closure;
  jni_fast_fn fast;
  void *fast_closure;
} jni_handler_t;

static int32_t g_handler_count;
static _Thread_local int g_raised;
static _Thread_local uint16_t g_raise_utf16[512];
static _Thread_local int32_t g_raise_len;
static _Thread_local void *g_raised_obj;

int32_t jni_handler_count(void) {
  return __atomic_load_n(&g_handler_count, __ATOMIC_RELAXED);
}

static void clear_raised_state_locked(void) {
  g_raised = 0;
  g_raise_len = 0;
  if (g_raised_obj != NULL) {
    moonbit_decref(g_raised_obj);
    g_raised_obj = NULL;
  }
}

void jni_note_raise(uint16_t *text) {
  int32_t n;
  int32_t i;
  int32_t limit = (int32_t)(sizeof(g_raise_utf16) / sizeof(g_raise_utf16[0]));
  clear_raised_state_locked();
  g_raised = 1;
  if (text == NULL) {
    return;
  }
  n = Moonbit_array_length(text);
  if (n > limit) {
    n = limit;
  }
  for (i = 0; i < n; i++) {
    g_raise_utf16[i] = text[i];
  }
  g_raise_len = n;
}

void jni_note_raise_obj(void *ex_obj) {
  clear_raised_state_locked();
  g_raised = 1;
  if (ex_obj != NULL) {
    moonbit_incref(ex_obj);
    g_raised_obj = ex_obj;
  }
}

extern void jni_gil_source_inc(void);
extern void jni_gil_source_dec(void);
extern int32_t jni_gil_hold(void);
extern void jni_gil_unhold(int32_t acquired);
extern void *jni_call_box_retain_state(void *p);
extern void jni_call_box_complete_state(void *raw_st);

int64_t jni_pin_handler(jni_invoke_fn invoke, void *closure) {
  jni_handler_t *handler = (jni_handler_t *)malloc(sizeof(jni_handler_t));
  if (handler == NULL) {
    return 0;
  }
  if (closure != NULL) {
    moonbit_incref(closure);
  }
  handler->invoke = invoke;
  handler->closure = closure;
  handler->fast = NULL;
  handler->fast_closure = NULL;
  __atomic_fetch_add(&g_handler_count, 1, __ATOMIC_RELAXED);
  jni_gil_source_inc();
  return (int64_t)(intptr_t)handler;
}

int64_t jni_pin_fast_handler(jni_invoke_fn invoke, void *closure,
                             jni_fast_fn fast, void *fast_closure) {
  jni_handler_t *handler = (jni_handler_t *)malloc(sizeof(jni_handler_t));
  if (handler == NULL) {
    return 0;
  }
  if (closure != NULL) {
    moonbit_incref(closure);
  }
  if (fast_closure != NULL) {
    moonbit_incref(fast_closure);
  }
  handler->invoke = invoke;
  handler->closure = closure;
  handler->fast = fast;
  handler->fast_closure = fast_closure;
  __atomic_fetch_add(&g_handler_count, 1, __ATOMIC_RELAXED);
  jni_gil_source_inc();
  return (int64_t)(intptr_t)handler;
}

static void release_handler(int64_t bits) {
  jni_handler_t *handler = (jni_handler_t *)(intptr_t)bits;
  void *closure;
  void *fast_closure;
  if (handler == NULL) {
    return;
  }
  closure = handler->closure;
  fast_closure = handler->fast_closure;
  handler->closure = NULL;
  handler->invoke = NULL;
  handler->fast_closure = NULL;
  handler->fast = NULL;
  free(handler);
  if (closure != NULL) {
    moonbit_decref(closure);
  }
  if (fast_closure != NULL) {
    moonbit_decref(fast_closure);
  }
  __atomic_fetch_sub(&g_handler_count, 1, __ATOMIC_RELAXED);
  jni_gil_source_dec();
}

static int32_t g_async_claimed;

typedef struct {
  jni_fire_fn invoke;
  void *closure;
  void *box_state;
} jni_spawn_ctx_t;

int32_t jni_async_claim(void) {
  return __sync_bool_compare_and_swap(&g_async_claimed, 0, 1) ? 1 : 0;
}

static void *async_spawn_thread(void *arg);
void jni_async_wake(void);

static void spawn_with_state(jni_fire_fn invoke, void *closure, void *box_state) {
  pthread_t thread;
  jni_spawn_ctx_t *ctx = (jni_spawn_ctx_t *)malloc(sizeof(jni_spawn_ctx_t));
  if (ctx == NULL) {
    if (box_state != NULL) {
      jni_call_box_complete_state(box_state);
    }
    return;
  }
  if (closure != NULL) {
    moonbit_incref(closure);
  }
  ctx->invoke = invoke;
  ctx->closure = closure;
  ctx->box_state = box_state;
  jni_gil_source_inc();
  if (pthread_create(&thread, NULL, async_spawn_thread, ctx) == 0) {
    pthread_detach(thread);
  } else {
    if (closure != NULL) {
      moonbit_decref(closure);
    }
    free(ctx);
    jni_gil_source_dec();
    if (box_state != NULL) {
      jni_call_box_complete_state(box_state);
    }
  }
}

void jni_async_spawn(jni_fire_fn invoke, void *closure) {
  spawn_with_state(invoke, closure, NULL);
}

void jni_async_spawn_box(jni_fire_fn invoke, void *closure, void *box) {
  void *st = jni_call_box_retain_state(box);
  spawn_with_state(invoke, closure, st);
}

static pthread_mutex_t g_wake_init_mu = PTHREAD_MUTEX_INITIALIZER;
static int g_wake_pipe[2] = {-1, -1};
static _Atomic int g_wake_ready = 0;

void jni_async_loop_init(void) {
  int fl;
  if (atomic_load_explicit(&g_wake_ready, memory_order_acquire) != 0) {
    return;
  }
  pthread_mutex_lock(&g_wake_init_mu);
  if (atomic_load_explicit(&g_wake_ready, memory_order_relaxed) == 0) {
    if (pipe(g_wake_pipe) == 0) {
      fl = fcntl(g_wake_pipe[0], F_GETFD);
      if (fl >= 0) (void)fcntl(g_wake_pipe[0], F_SETFD, fl | FD_CLOEXEC);
      fl = fcntl(g_wake_pipe[1], F_GETFD);
      if (fl >= 0) (void)fcntl(g_wake_pipe[1], F_SETFD, fl | FD_CLOEXEC);
      fl = fcntl(g_wake_pipe[0], F_GETFL);
      if (fl >= 0) (void)fcntl(g_wake_pipe[0], F_SETFL, fl | O_NONBLOCK);
      fl = fcntl(g_wake_pipe[1], F_GETFL);
      if (fl >= 0) (void)fcntl(g_wake_pipe[1], F_SETFL, fl | O_NONBLOCK);
      atomic_store_explicit(&g_wake_ready, 1, memory_order_release);
    }
  }
  pthread_mutex_unlock(&g_wake_init_mu);
}

static void drain_wake(void) {
  char buf[64];
  if (atomic_load_explicit(&g_wake_ready, memory_order_acquire) == 0) {
    return;
  }
  while (read(g_wake_pipe[0], buf, sizeof(buf)) > 0) {
  }
}

static void wait_wake(int32_t timeout_ms) {
  struct pollfd pfd;
  if (atomic_load_explicit(&g_wake_ready, memory_order_acquire) == 0) {
    return;
  }
  pfd.fd = g_wake_pipe[0];
  pfd.events = POLLIN;
  (void)poll(&pfd, 1, timeout_ms);
  drain_wake();
}

void jni_async_wake(void) {
  char byte = 1;
  if (atomic_load_explicit(&g_wake_ready, memory_order_acquire) == 0) {
    return;
  }
  (void)write(g_wake_pipe[1], &byte, 1);
}

void jni_async_stop(void) {}

int64_t jni_object_bits(void *obj) {
  if (obj == NULL) {
    return 0;
  }
  return (int64_t)(intptr_t)(*(void **)obj);
}

void *jni_bits_object(int64_t bits) {
  void *obj = (void *)(intptr_t)bits;
  /* C decrefs the packed slot after the callback. The MoonBit value needs its own ref. */
  if (obj != NULL) {
    moonbit_incref(obj);
  }
  return obj;
}

void *jni_as_nullable(void *obj) { return obj; }

void *jni_nullable_null(void) { return NULL; }

int32_t jni_wb_fixed_obj_matches(void **objs, int32_t n, void *first,
                                 void *second) {
  if (objs == NULL || n != 2 || (int32_t)Moonbit_array_length(objs) < 2) {
    return 0;
  }
  return (objs[0] == first && objs[1] == second) ? 1 : 0;
}

#ifdef __ANDROID__

#include <android/log.h>
#include <android/looper.h>
#include <jni.h>
#include <sys/eventfd.h>

#include "runtime.h"

static jclass g_handler_class;
static int g_natives_registered;

static jobject unwrap_obj(void *p) {
  if (p == NULL) {
    return NULL;
  }
  return *(jobject *)p;
}

static jobject class_loader(void) { return (jobject)jni_app_loader(); }

static jobject native_invoke(JNIEnv *env, jclass cls, jlong handle, jstring name,
                             jobjectArray args);
static void native_invoke_v(JNIEnv *env, jclass cls, jlong handle, jstring name,
                            jobject self);
static void native_invoke_iv(JNIEnv *env, jclass cls, jlong handle, jstring name,
                             jobject self, jint a0);
static void native_invoke_iiv(JNIEnv *env, jclass cls, jlong handle,
                              jstring name, jobject self, jint a0, jint a1);
static void native_invoke_iiiiv(JNIEnv *env, jclass cls, jlong handle,
                                jstring name, jobject self, jint a0, jint a1,
                                jint a2, jint a3);
static void native_invoke_ziiiiv(JNIEnv *env, jclass cls, jlong handle,
                                 jstring name, jobject self, jboolean a0,
                                 jint a1, jint a2, jint a3, jint a4);
static void native_invoke_lv(JNIEnv *env, jclass cls, jlong handle,
                             jstring name, jobject self, jobject obj0);
static jboolean native_invoke_lz(JNIEnv *env, jclass cls, jlong handle,
                                 jstring name, jobject self, jobject obj0);
static void native_release(JNIEnv *env, jclass cls, jlong handle);
static void native_free(JNIEnv *env, jclass cls, jlong ptr);
static void native_bootstrap(JNIEnv *env, jclass cls, jobject owner);

static void native_write_java_crash(JNIEnv *env, jclass cls, jbyteArray data) {
  jsize len;
  jbyte *buf;
  (void)cls;
  if (data == NULL) {
    return;
  }
  len = (*env)->GetArrayLength(env, data);
  if (len <= 0) {
    return;
  }
  buf = (*env)->GetByteArrayElements(env, data, NULL);
  if (buf != NULL) {
    jni_write_crash_bytes((const char *)buf, (int32_t)len);
    (*env)->ReleaseByteArrayElements(env, data, buf, JNI_ABORT);
  }
}

static int register_handler(JNIEnv *env) {
  JNINativeMethod methods[12];
  jclass local;
  if (g_natives_registered) {
    return 1;
  }
  local = jni_find_app_class(env, "mbt/runtime/MbtHandler");
  if (local == NULL) {
    return 0;
  }
  methods[0].name = "nativeInvoke";
  methods[0].signature =
      "(JLjava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;";
  methods[0].fnPtr = (void *)native_invoke;
  methods[1].name = "release";
  methods[1].signature = "(J)V";
  methods[1].fnPtr = (void *)native_release;
  methods[2].name = "nativeFree";
  methods[2].signature = "(J)V";
  methods[2].fnPtr = (void *)native_free;
  methods[3].name = "nativeInvokeV";
  methods[3].signature = "(JLjava/lang/String;Ljava/lang/Object;)V";
  methods[3].fnPtr = (void *)native_invoke_v;
  methods[4].name = "nativeInvokeIV";
  methods[4].signature = "(JLjava/lang/String;Ljava/lang/Object;I)V";
  methods[4].fnPtr = (void *)native_invoke_iv;
  methods[5].name = "nativeInvokeIIV";
  methods[5].signature = "(JLjava/lang/String;Ljava/lang/Object;II)V";
  methods[5].fnPtr = (void *)native_invoke_iiv;
  methods[6].name = "nativeInvokeIIIIV";
  methods[6].signature = "(JLjava/lang/String;Ljava/lang/Object;IIII)V";
  methods[6].fnPtr = (void *)native_invoke_iiiiv;
  methods[7].name = "nativeInvokeZIIIIV";
  methods[7].signature = "(JLjava/lang/String;Ljava/lang/Object;ZIIII)V";
  methods[7].fnPtr = (void *)native_invoke_ziiiiv;
  methods[8].name = "nativeInvokeLV";
  methods[8].signature =
      "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)V";
  methods[8].fnPtr = (void *)native_invoke_lv;
  methods[9].name = "nativeInvokeLZ";
  methods[9].signature =
      "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)Z";
  methods[9].fnPtr = (void *)native_invoke_lz;
  methods[10].name = "nativeBootstrap";
  methods[10].signature = "(Ljava/lang/Object;)V";
  methods[10].fnPtr = (void *)native_bootstrap;
  methods[11].name = "nativeWriteJavaCrash";
  methods[11].signature = "([B)V";
  methods[11].fnPtr = (void *)native_write_java_crash;
  if ((*env)->RegisterNatives(env, local, methods, 12) != 0) {
    (*env)->ExceptionClear(env);
    (*env)->DeleteLocalRef(env, local);
    return 0;
  }
  g_handler_class = (jclass)(*env)->NewGlobalRef(env, local);
  (*env)->DeleteLocalRef(env, local);
  g_natives_registered = g_handler_class != NULL;
  return g_natives_registered;
}

void jni_register_host(JNIEnv *env);

void jni_register_natives(JavaVM *vm) {
  JNIEnv *env = NULL;
  if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
    return;
  }
  (void)register_handler(env);
  jni_register_host(env);
}

void jni_release_handler(int64_t bits) {
  JNI_GIL_HOLD_SCOPE;
  release_handler(bits);
}

static uint16_t *moon_string(JNIEnv *env, jstring text) {
  jsize n;
  uint16_t *out;
  if (text == NULL) {
    return moonbit_make_string(0, 0);
  }
  n = (*env)->GetStringLength(env, text);
  if (n <= 0) {
    return moonbit_make_string(0, 0);
  }
  out = moonbit_make_string_raw(n);
  (*env)->GetStringRegion(env, text, 0, n, out);
  return out;
}

static void *call_handler(JNIEnv *env, jlong handle, jstring name, jobjectArray args) {
  jni_handler_t *handler = (jni_handler_t *)(intptr_t)handle;
  jsize n = 0;
  jsize i;
  int64_t *packed;
  uint16_t *text;
  void *result;
  if (handler == NULL || handler->invoke == NULL) {
    return NULL;
  }
  if (args != NULL) {
    n = (*env)->GetArrayLength(env, args);
  }
  packed = moonbit_make_int64_array(n, 0);
  for (i = 0; i < n; i++) {
    jobject local = (*env)->GetObjectArrayElement(env, args, i);
    void *wrapped = NULL;
    if (local != NULL) {
      wrapped = jni_promote(env, local);
    }
    packed[i] = (int64_t)(intptr_t)wrapped;
  }
  text = moon_string(env, name);
  clear_raised_state_locked();
  {
    /* Snapshot onto stack so self-release during invoke cannot UAF handler. */
    jni_invoke_fn invoke_fn = handler->invoke;
    void *closure = handler->closure;
    if (closure != NULL) {
      moonbit_incref(closure);
    }
    result = invoke_fn(closure, text, packed);
    if (closure != NULL) {
      moonbit_decref(closure);
    }
  }
  moonbit_decref(text);
  // The handler may return one of the argument objects. Keep that object
  // alive across the argument decrefs; native_invoke drops it afterwards.
  if (result != NULL) {
    moonbit_incref(result);
  }
  for (i = 0; i < n; i++) {
    if (packed[i] != 0) {
      moonbit_decref((void *)(intptr_t)packed[i]);
    }
  }
  moonbit_decref(packed);
  if (g_raised && result != NULL) {
    moonbit_decref(result);
    return NULL;
  }
  return result;
}

static void throw_raised_to_java(JNIEnv *env, jthrowable raised_local) {
  if (raised_local != NULL) {
    (*env)->Throw(env, raised_local);
    (*env)->DeleteLocalRef(env, raised_local);
    return;
  }
  jclass runtime = (*env)->FindClass(env, "java/lang/RuntimeException");
  if (runtime == NULL) {
    return;
  }
  if (g_raise_len > 0) {
    jstring jmsg = (*env)->NewString(env, g_raise_utf16, (jsize)g_raise_len);
    jmethodID ctor = (*env)->GetMethodID(env, runtime, "<init>",
                                         "(Ljava/lang/String;)V");
    if (jmsg != NULL && ctor != NULL) {
      jobject ex = (*env)->NewObject(env, runtime, ctor, jmsg);
      (*env)->DeleteLocalRef(env, jmsg);
      if (ex != NULL) {
        (*env)->Throw(env, (jthrowable)ex);
        (*env)->DeleteLocalRef(env, ex);
        (*env)->DeleteLocalRef(env, runtime);
        return;
      }
    } else if (jmsg != NULL) {
      (*env)->DeleteLocalRef(env, jmsg);
    }
  }
  (*env)->ThrowNew(env, runtime, "jni");
  (*env)->DeleteLocalRef(env, runtime);
}

static jobject native_invoke(JNIEnv *env, jclass cls, jlong handle, jstring name,
                             jobjectArray args) {
  int nested = jni_in_native();
  void *result;
  jobject local = NULL;
  jthrowable raised_local = NULL;
  int did_raise = 0;
  (void)cls;
  if (!nested) {
    jni_env_enter(env);
  }
  {
    JNI_GIL_HOLD_SCOPE;
    result = call_handler(env, handle, name, args);
    if (result != NULL) {
      jobject global = unwrap_obj(result);
      if (global != NULL) {
        local = (*env)->NewLocalRef(env, global);
      }
      moonbit_decref(result);
    }
    if (g_raised) {
      did_raise = 1;
      if (g_raised_obj != NULL) {
        jobject global_ex = unwrap_obj(g_raised_obj);
        if (global_ex != NULL) {
          raised_local = (jthrowable)(*env)->NewLocalRef(env, global_ex);
        }
        moonbit_decref(g_raised_obj);
        g_raised_obj = NULL;
      }
      g_raised = 0;
    }
  }
  if (did_raise) {
    if (!nested) {
      jni_leave_native();
    }
    throw_raised_to_java(env, raised_local);
    g_raise_len = 0;
  } else if (!nested) {
    jni_entry_exit(env);
  }
  return local;
}

static int32_t call_fast_handler(JNIEnv *env, jlong handle, jstring name,
                                 jobject self_obj, jobject obj0, int32_t a0,
                                 int32_t a1, int32_t a2, int32_t a3, int32_t a4,
                                 int32_t need_bool_ret, int32_t arity,
                                 int32_t has_obj0, int32_t a0_is_bool) {
  jni_handler_t *handler = (jni_handler_t *)(intptr_t)handle;
  int32_t ret = 0;
  int64_t self_bits = 0;
  int64_t obj0_bits = 0;
  uint16_t *text;
  if (handler == NULL) {
    return 0;
  }
  if (handler->fast != NULL) {
    if (self_obj != NULL) {
      jobject local_self = (*env)->NewLocalRef(env, self_obj);
      if (local_self != NULL) {
        self_bits = (int64_t)(intptr_t)jni_promote(env, local_self);
      }
    }
    if (obj0 != NULL) {
      jobject local_obj0 = (*env)->NewLocalRef(env, obj0);
      if (local_obj0 != NULL) {
        obj0_bits = (int64_t)(intptr_t)jni_promote(env, local_obj0);
      }
    }
    text = moon_string(env, name);
    clear_raised_state_locked();
    {
      /* Snapshot onto stack so self-release during fast invoke cannot UAF handler. */
      jni_fast_fn fast_fn = handler->fast;
      void *fast_closure = handler->fast_closure;
      if (fast_closure != NULL) {
        moonbit_incref(fast_closure);
      }
      ret = fast_fn(fast_closure, text, self_bits, obj0_bits, a0, a1, a2, a3,
                    a4);
      if (fast_closure != NULL) {
        moonbit_decref(fast_closure);
      }
    }
    moonbit_decref(text);
    if (self_bits != 0) {
      moonbit_decref((void *)(intptr_t)self_bits);
    }
    if (obj0_bits != 0) {
      moonbit_decref((void *)(intptr_t)obj0_bits);
    }
    return ret;
  }
  if (handler->invoke != NULL) {
    jclass obj_cls = (*env)->FindClass(env, "java/lang/Object");
    jobjectArray arr = NULL;
    void *result;
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      if (obj_cls != NULL) {
        (*env)->DeleteLocalRef(env, obj_cls);
        obj_cls = NULL;
      }
    }
    if (obj_cls != NULL) {
      arr = (*env)->NewObjectArray(env, arity + 1, obj_cls, NULL);
      (*env)->DeleteLocalRef(env, obj_cls);
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        if (arr != NULL) {
          (*env)->DeleteLocalRef(env, arr);
          arr = NULL;
        }
      }
    }
    if (arr != NULL) {
      (*env)->SetObjectArrayElement(env, arr, 0, self_obj);
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
      }
      if (has_obj0) {
        (*env)->SetObjectArrayElement(env, arr, 1, obj0);
        if ((*env)->ExceptionCheck(env)) {
          (*env)->ExceptionClear(env);
        }
      } else if (arity > 0) {
        jint ints[5] = {a0, a1, a2, a3, a4};
        jclass int_cls = (*env)->FindClass(env, "java/lang/Integer");
        jmethodID int_val = NULL;
        int32_t idx = 0;
        if ((*env)->ExceptionCheck(env)) {
          (*env)->ExceptionClear(env);
          if (int_cls != NULL) {
            (*env)->DeleteLocalRef(env, int_cls);
            int_cls = NULL;
          }
        }
        if (int_cls != NULL) {
          int_val = (*env)->GetStaticMethodID(env, int_cls, "valueOf",
                                              "(I)Ljava/lang/Integer;");
          if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            int_val = NULL;
          }
        }
        if (a0_is_bool) {
          jclass bool_cls = (*env)->FindClass(env, "java/lang/Boolean");
          jmethodID bool_val = NULL;
          if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            if (bool_cls != NULL) {
              (*env)->DeleteLocalRef(env, bool_cls);
              bool_cls = NULL;
            }
          }
          if (bool_cls != NULL) {
            bool_val = (*env)->GetStaticMethodID(env, bool_cls, "valueOf",
                                                 "(Z)Ljava/lang/Boolean;");
            if ((*env)->ExceptionCheck(env)) {
              (*env)->ExceptionClear(env);
              bool_val = NULL;
            }
          }
          if (bool_cls != NULL && bool_val != NULL) {
            jobject bv = NULL;
            {
              JNI_GIL_RELEASE_SCOPE;
              bv = (*env)->CallStaticObjectMethod(env, bool_cls, bool_val,
                                                  a0 ? JNI_TRUE : JNI_FALSE);
              if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                if (bv != NULL) {
                  (*env)->DeleteLocalRef(env, bv);
                  bv = NULL;
                }
              }
            }
            if (bv != NULL) {
              (*env)->SetObjectArrayElement(env, arr, 1, bv);
              if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
              }
              (*env)->DeleteLocalRef(env, bv);
            }
          }
          if (bool_cls != NULL) (*env)->DeleteLocalRef(env, bool_cls);
          idx = 1;
        }
        if (int_cls != NULL && int_val != NULL) {
          for (; idx < arity; idx++) {
            jobject iv = NULL;
            {
              JNI_GIL_RELEASE_SCOPE;
              iv = (*env)->CallStaticObjectMethod(env, int_cls, int_val,
                                                  ints[idx]);
              if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                if (iv != NULL) {
                  (*env)->DeleteLocalRef(env, iv);
                  iv = NULL;
                }
              }
            }
            if (iv != NULL) {
              (*env)->SetObjectArrayElement(env, arr, idx + 1, iv);
              if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
              }
              (*env)->DeleteLocalRef(env, iv);
            }
          }
        }
        if (int_cls != NULL) (*env)->DeleteLocalRef(env, int_cls);
      }
    }
    result = call_handler(env, handle, name, arr);
    if (arr != NULL) {
      (*env)->DeleteLocalRef(env, arr);
    }
    if (result != NULL) {
      if (need_bool_ret) {
        jobject global = unwrap_obj(result);
        if (global != NULL) {
          jclass bcls = (*env)->FindClass(env, "java/lang/Boolean");
          jmethodID bval = NULL;
          if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            if (bcls != NULL) {
              (*env)->DeleteLocalRef(env, bcls);
              bcls = NULL;
            }
          }
          if (bcls != NULL) {
            bval = (*env)->GetMethodID(env, bcls, "booleanValue", "()Z");
            if ((*env)->ExceptionCheck(env)) {
              (*env)->ExceptionClear(env);
              bval = NULL;
            }
          }
          if (bcls != NULL && bval != NULL &&
              (*env)->IsInstanceOf(env, global, bcls)) {
            jboolean bres = JNI_FALSE;
            {
              JNI_GIL_RELEASE_SCOPE;
              bres = (*env)->CallBooleanMethod(env, global, bval);
              if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                bres = JNI_FALSE;
              }
            }
            ret = bres ? 1 : 0;
          }
          if (bcls != NULL) (*env)->DeleteLocalRef(env, bcls);
        }
      }
      moonbit_decref(result);
    }
  }
  return ret;
}

static int32_t run_fast_invoke(JNIEnv *env, jlong handle, jstring name,
                               jobject self, jobject obj0, int32_t a0,
                               int32_t a1, int32_t a2, int32_t a3, int32_t a4,
                               int32_t need_bool_ret, int32_t arity,
                               int32_t has_obj0, int32_t a0_is_bool) {
  int nested = jni_in_native();
  int32_t ret;
  jthrowable raised_local = NULL;
  int did_raise = 0;
  if (!nested) {
    jni_env_enter(env);
  }
  {
    JNI_GIL_HOLD_SCOPE;
    ret = call_fast_handler(env, handle, name, self, obj0, a0, a1, a2, a3, a4,
                            need_bool_ret, arity, has_obj0, a0_is_bool);
    if (g_raised) {
      did_raise = 1;
      if (g_raised_obj != NULL) {
        jobject global_ex = unwrap_obj(g_raised_obj);
        if (global_ex != NULL) {
          raised_local = (jthrowable)(*env)->NewLocalRef(env, global_ex);
        }
        moonbit_decref(g_raised_obj);
        g_raised_obj = NULL;
      }
      g_raised = 0;
    }
  }
  if (did_raise) {
    if (!nested) {
      jni_leave_native();
    }
    throw_raised_to_java(env, raised_local);
    g_raise_len = 0;
  } else if (!nested) {
    jni_entry_exit(env);
  }
  return ret;
}

static void native_invoke_v(JNIEnv *env, jclass cls, jlong handle, jstring name,
                            jobject self) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, NULL, 0, 0, 0, 0, 0, 0, 0, 0,
                        0);
}

static void native_invoke_iv(JNIEnv *env, jclass cls, jlong handle, jstring name,
                             jobject self, jint a0) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, NULL, a0, 0, 0, 0, 0, 0, 1, 0,
                        0);
}

static void native_invoke_iiv(JNIEnv *env, jclass cls, jlong handle,
                              jstring name, jobject self, jint a0, jint a1) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, NULL, a0, a1, 0, 0, 0, 0, 2, 0,
                        0);
}

static void native_invoke_iiiiv(JNIEnv *env, jclass cls, jlong handle,
                                jstring name, jobject self, jint a0, jint a1,
                                jint a2, jint a3) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, NULL, a0, a1, a2, a3, 0, 0, 4,
                        0, 0);
}

static void native_invoke_ziiiiv(JNIEnv *env, jclass cls, jlong handle,
                                 jstring name, jobject self, jboolean a0,
                                 jint a1, jint a2, jint a3, jint a4) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, NULL, a0 ? 1 : 0, a1, a2, a3,
                        a4, 0, 5, 0, 1);
}

static void native_invoke_lv(JNIEnv *env, jclass cls, jlong handle,
                             jstring name, jobject self, jobject obj0) {
  (void)cls;
  (void)run_fast_invoke(env, handle, name, self, obj0, 0, 0, 0, 0, 0, 0, 1, 1,
                        0);
}

static jboolean native_invoke_lz(JNIEnv *env, jclass cls, jlong handle,
                                 jstring name, jobject self, jobject obj0) {
  (void)cls;
  return run_fast_invoke(env, handle, name, self, obj0, 0, 0, 0, 0, 0, 1, 1, 1,
                         0) != 0
             ? JNI_TRUE
             : JNI_FALSE;
}

static void native_release(JNIEnv *env, jclass cls, jlong handle) {
  int nested = jni_in_native();
  (void)cls;
  if (!nested) {
    jni_env_enter(env);
  }
  jni_release_handler(handle);
  if (!nested) {
    jni_entry_exit(env);
  }
}

static void native_free(JNIEnv *env, jclass cls, jlong ptr) {
  (void)env;
  (void)cls;
  if (ptr != 0) {
    free((void *)(uintptr_t)ptr);
  }
}

static void native_bootstrap(JNIEnv *env, jclass cls, jobject owner) {
  (void)cls;
  jni_bootstrap_from_java(env, owner);
}

int32_t jni_track_native(JNIEnv *env, jobject owner, void *ptr) {
  jmethodID track_mid;
  if (env == NULL || owner == NULL || ptr == NULL || !register_handler(env)) {
    return 0;
  }
  track_mid = (*env)->GetStaticMethodID(env, g_handler_class, "trackNative",
                                        "(Ljava/lang/Object;J)V");
  if ((*env)->ExceptionCheck(env) || track_mid == NULL) {
    jni_capture_exception(env);
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    (*env)->CallStaticVoidMethod(env, g_handler_class, track_mid, owner,
                                 (jlong)(uintptr_t)ptr);
  }
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return 0;
  }
  return 1;
}

static void *new_proxy_impl(int64_t handle, void **classes, int32_t n,
                            const char *factory_name) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass class_cls = NULL;
  jobjectArray ifaces = NULL;
  jmethodID proxy = NULL;
  jobject result = NULL;
  jobject loader = NULL;
  int loader_is_local = 0;
  int32_t i;
  void *wrapped;
  if (env == NULL || !register_handler(env) || n <= 0 || classes == NULL ||
      (int32_t)Moonbit_array_length(classes) < n) {
    return NULL;
  }
  class_cls = (*env)->FindClass(env, "java/lang/Class");
  if ((*env)->ExceptionCheck(env) || class_cls == NULL) {
    jni_capture_exception(env);
    if (class_cls != NULL) {
      (*env)->DeleteLocalRef(env, class_cls);
    }
    return NULL;
  }
  ifaces = (*env)->NewObjectArray(env, n, class_cls, NULL);
  if ((*env)->ExceptionCheck(env) || ifaces == NULL) {
    jni_capture_exception(env);
    if (ifaces != NULL) {
      (*env)->DeleteLocalRef(env, ifaces);
    }
    (*env)->DeleteLocalRef(env, class_cls);
    return NULL;
  }
  for (i = 0; i < n; i++) {
    (*env)->SetObjectArrayElement(env, ifaces, i, unwrap_obj(classes[i]));
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      (*env)->DeleteLocalRef(env, ifaces);
      (*env)->DeleteLocalRef(env, class_cls);
      return NULL;
    }
  }
  proxy = (*env)->GetStaticMethodID(
      env, g_handler_class, factory_name,
      "(Ljava/lang/ClassLoader;[Ljava/lang/Class;J)Ljava/lang/Object;");
  if ((*env)->ExceptionCheck(env) || proxy == NULL) {
    jni_capture_exception(env);
    (*env)->DeleteLocalRef(env, ifaces);
    (*env)->DeleteLocalRef(env, class_cls);
    return NULL;
  }
  loader = class_loader();
  if (loader == NULL) {
    jclass hcls = (*env)->GetObjectClass(env, g_handler_class);
    jmethodID get_cl = NULL;
    if (hcls != NULL && !(*env)->ExceptionCheck(env)) {
      get_cl = (*env)->GetMethodID(env, hcls, "getClassLoader",
                                   "()Ljava/lang/ClassLoader;");
    }
    if (hcls != NULL) {
      (*env)->DeleteLocalRef(env, hcls);
    }
    if ((*env)->ExceptionCheck(env) || get_cl == NULL) {
      jni_capture_exception(env);
      (*env)->DeleteLocalRef(env, ifaces);
      (*env)->DeleteLocalRef(env, class_cls);
      return NULL;
    }
    {
      JNI_GIL_RELEASE_SCOPE;
      loader = (*env)->CallObjectMethod(env, g_handler_class, get_cl);
    }
    if (loader != NULL) {
      loader_is_local = 1;
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (loader_is_local) {
        (*env)->DeleteLocalRef(env, loader);
      }
      (*env)->DeleteLocalRef(env, ifaces);
      (*env)->DeleteLocalRef(env, class_cls);
      return NULL;
    }
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    result = (*env)->CallStaticObjectMethod(env, g_handler_class, proxy, loader,
                                             ifaces, (jlong)handle);
  }
  if (loader_is_local && loader != NULL) {
    (*env)->DeleteLocalRef(env, loader);
  }
  (*env)->DeleteLocalRef(env, ifaces);
  (*env)->DeleteLocalRef(env, class_cls);
  if ((*env)->ExceptionCheck(env) || result == NULL) {
    if (result != NULL) {
      (*env)->DeleteLocalRef(env, result);
    }
    jni_capture_exception(env);
    return NULL;
  }
  wrapped = jni_promote(env, result);
  return wrapped;
}

void *jni_new_proxy(int64_t handle, void **classes, int32_t n) {
  return new_proxy_impl(handle, classes, n, "proxy");
}

void *jni_new_proxy_sig(int64_t handle, void **classes, int32_t n) {
  return new_proxy_impl(handle, classes, n, "proxySig");
}

void jni_post_main(void *task) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass looper_cls = NULL;
  jclass handler_cls = NULL;
  jmethodID get_main = NULL;
  jmethodID init = NULL;
  jmethodID post = NULL;
  jobject main_looper = NULL;
  jobject handler = NULL;
  if (env == NULL || task == NULL) {
    return;
  }
  looper_cls = (*env)->FindClass(env, "android/os/Looper");
  if ((*env)->ExceptionCheck(env) || looper_cls == NULL) {
    jni_capture_exception(env);
    if (looper_cls != NULL) {
      (*env)->DeleteLocalRef(env, looper_cls);
    }
    return;
  }
  handler_cls = (*env)->FindClass(env, "android/os/Handler");
  if ((*env)->ExceptionCheck(env) || handler_cls == NULL) {
    jni_capture_exception(env);
    if (handler_cls != NULL) {
      (*env)->DeleteLocalRef(env, handler_cls);
    }
    (*env)->DeleteLocalRef(env, looper_cls);
    return;
  }
  get_main = (*env)->GetStaticMethodID(env, looper_cls, "getMainLooper",
                                       "()Landroid/os/Looper;");
  if (!(*env)->ExceptionCheck(env) && get_main != NULL) {
    init = (*env)->GetMethodID(env, handler_cls, "<init>", "(Landroid/os/Looper;)V");
  }
  if (!(*env)->ExceptionCheck(env) && init != NULL) {
    post = (*env)->GetMethodID(env, handler_cls, "post", "(Ljava/lang/Runnable;)Z");
  }
  if (!(*env)->ExceptionCheck(env) && get_main != NULL && init != NULL &&
      post != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    main_looper = (*env)->CallStaticObjectMethod(env, looper_cls, get_main);
    if (!(*env)->ExceptionCheck(env) && main_looper != NULL) {
      handler = (*env)->NewObject(env, handler_cls, init, main_looper);
    }
    if (!(*env)->ExceptionCheck(env) && handler != NULL) {
      (void)(*env)->CallBooleanMethod(env, handler, post, unwrap_obj(task));
    }
  }
  if (main_looper != NULL) {
    (*env)->DeleteLocalRef(env, main_looper);
  }
  if (handler != NULL) {
    (*env)->DeleteLocalRef(env, handler);
  }
  (*env)->DeleteLocalRef(env, looper_cls);
  (*env)->DeleteLocalRef(env, handler_cls);
  jni_capture_exception(env);
}

void *jni_main_handler_new(void) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass looper_cls;
  jclass handler_cls;
  jmethodID get_main;
  jmethodID init;
  jobject main_looper = NULL;
  jobject handler = NULL;
  if (env == NULL) {
    return NULL;
  }
  looper_cls = (*env)->FindClass(env, "android/os/Looper");
  handler_cls = (*env)->FindClass(env, "android/os/Handler");
  if (looper_cls == NULL || handler_cls == NULL) {
    if (looper_cls != NULL) {
      (*env)->DeleteLocalRef(env, looper_cls);
    }
    if (handler_cls != NULL) {
      (*env)->DeleteLocalRef(env, handler_cls);
    }
    jni_capture_exception(env);
    return NULL;
  }
  get_main = (*env)->GetStaticMethodID(env, looper_cls, "getMainLooper",
                                       "()Landroid/os/Looper;");
  init = (*env)->GetMethodID(env, handler_cls, "<init>", "(Landroid/os/Looper;)V");
  if (get_main != NULL && init != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    main_looper = (*env)->CallStaticObjectMethod(env, looper_cls, get_main);
    if (main_looper != NULL && !(*env)->ExceptionCheck(env)) {
      handler = (*env)->NewObject(env, handler_cls, init, main_looper);
    }
  }
  if (main_looper != NULL) {
    (*env)->DeleteLocalRef(env, main_looper);
  }
  (*env)->DeleteLocalRef(env, looper_cls);
  (*env)->DeleteLocalRef(env, handler_cls);
  if ((*env)->ExceptionCheck(env) || handler == NULL) {
    if (handler != NULL) {
      (*env)->DeleteLocalRef(env, handler);
    }
    jni_capture_exception(env);
    return NULL;
  }
  return jni_promote(env, handler);
}

int32_t jni_handler_post_delayed(void *handler_obj, void *task,
                                 int64_t delay_ms) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass handler_cls;
  jmethodID post_delayed;
  jboolean ok = JNI_FALSE;
  if (env == NULL || handler_obj == NULL || task == NULL) {
    return 0;
  }
  handler_cls = (*env)->FindClass(env, "android/os/Handler");
  if (handler_cls == NULL) {
    jni_capture_exception(env);
    return 0;
  }
  post_delayed = (*env)->GetMethodID(env, handler_cls, "postDelayed",
                                     "(Ljava/lang/Runnable;J)Z");
  if (post_delayed != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    ok = (*env)->CallBooleanMethod(env, unwrap_obj(handler_obj), post_delayed,
                                   unwrap_obj(task), (jlong)delay_ms);
  }
  (*env)->DeleteLocalRef(env, handler_cls);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return 0;
  }
  return ok ? 1 : 0;
}

void jni_handler_remove_callbacks(void *handler_obj, void *task) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass handler_cls;
  jmethodID remove_cb;
  if (env == NULL || handler_obj == NULL || task == NULL) {
    return;
  }
  handler_cls = (*env)->FindClass(env, "android/os/Handler");
  if (handler_cls == NULL) {
    jni_capture_exception(env);
    return;
  }
  remove_cb = (*env)->GetMethodID(env, handler_cls, "removeCallbacks",
                                  "(Ljava/lang/Runnable;)V");
  if (remove_cb != NULL) {
    JNI_GIL_RELEASE_SCOPE;
    (*env)->CallVoidMethod(env, unwrap_obj(handler_obj), remove_cb,
                           unwrap_obj(task));
  }
  (*env)->DeleteLocalRef(env, handler_cls);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
  }
}

typedef struct {
  jweak ref;
} jni_weak_t;

static void weak_finalize(void *p) {
  jni_weak_t *weak = (jni_weak_t *)p;
  JNIEnv *env;
  jweak ref = weak->ref;
  if (ref == NULL) {
    return;
  }
  weak->ref = NULL;
  /* Never release the MoonBit GIL or AttachCurrentThread() inside a finalizer:
   * delete directly when attached, otherwise defer to an attached thread. */
  env = jni_try_env_attached();
  if (env != NULL) {
    (*env)->DeleteWeakGlobalRef(env, ref);
  } else {
    jni_defer_delete_ref((jobject)ref, 1);
  }
}

void *jni_weak_new(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jweak ref = NULL;
  jni_weak_t *weak;
  if (env != NULL && obj != NULL) {
    jobject target = unwrap_obj(obj);
    if (target != NULL) {
      JNI_GIL_LEAF_SCOPE;
      ref = (*env)->NewWeakGlobalRef(env, target);
    }
  }
  /* Always return a valid GC external object for non-#external JWeak. */
  weak = (jni_weak_t *)moonbit_make_external_object(weak_finalize,
                                                    sizeof(jni_weak_t));
  weak->ref = ref;
  return weak;
}

int32_t jni_weak_cleared(void *weak_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jni_weak_t *weak = (jni_weak_t *)weak_obj;
  jobject local;
  int cleared;
  if (env == NULL || weak == NULL || weak->ref == NULL) {
    return 1;
  }
  local = (*env)->NewLocalRef(env, weak->ref);
  cleared = local == NULL;
  if (local != NULL) {
    (*env)->DeleteLocalRef(env, local);
  }
  return cleared ? 1 : 0;
}

void *jni_weak_upgrade(void *weak_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jni_weak_t *weak = (jni_weak_t *)weak_obj;
  jobject local;
  if (env == NULL || weak == NULL || weak->ref == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    local = (*env)->NewLocalRef(env, weak->ref);
  }
  if (local == NULL) {
    return NULL;
  }
  return jni_promote(env, local);
}

int32_t jni_is_main_thread(void) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass looper_cls;
  jmethodID my_looper;
  jmethodID main_looper;
  jobject cur;
  jobject main_obj;
  int same = 0;
  if (env == NULL) {
    return 0;
  }
  looper_cls = (*env)->FindClass(env, "android/os/Looper");
  if (looper_cls == NULL) {
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    return 0;
  }
  my_looper = (*env)->GetStaticMethodID(env, looper_cls, "myLooper",
                                        "()Landroid/os/Looper;");
  main_looper = (*env)->GetStaticMethodID(env, looper_cls, "getMainLooper",
                                          "()Landroid/os/Looper;");
  if (my_looper != NULL && main_looper != NULL) {
    cur = (*env)->CallStaticObjectMethod(env, looper_cls, my_looper);
    main_obj = (*env)->CallStaticObjectMethod(env, looper_cls, main_looper);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    } else {
      same = (cur != NULL && main_obj != NULL &&
              (*env)->IsSameObject(env, cur, main_obj))
                 ? 1
                 : 0;
    }
    if (cur != NULL) {
      (*env)->DeleteLocalRef(env, cur);
    }
    if (main_obj != NULL) {
      (*env)->DeleteLocalRef(env, main_obj);
    }
  } else if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
  (*env)->DeleteLocalRef(env, looper_cls);
  return same;
}

static void *async_spawn_thread(void *arg) {
  jni_spawn_ctx_t *ctx = (jni_spawn_ctx_t *)arg;
  jni_fire_fn invoke;
  void *closure;
  void *box_state;
  if (ctx == NULL) {
    return NULL;
  }
  invoke = ctx->invoke;
  closure = ctx->closure;
  box_state = ctx->box_state;
  free(ctx);
  {
    JNI_GIL_HOLD_SCOPE;
    if (invoke != NULL) {
      invoke(closure);
    }
    if (closure != NULL) {
      moonbit_decref(closure);
    }
  }
  if (box_state != NULL) {
    jni_call_box_complete_state(box_state);
    jni_async_wake();
  }
  jni_gil_source_dec();
  return NULL;
}

void jni_async_poll(int32_t timeout_ms) {
  int32_t token = jni_gil_release();
  wait_wake(timeout_ms);
  jni_gil_restore(token);
}

static pthread_mutex_t g_main_looper_mu = PTHREAD_MUTEX_INITIALIZER;
static ALooper *g_main_looper = NULL;

void jni_capture_main_looper(void) {
  ALooper *l;
  if (__atomic_load_n(&g_main_looper, __ATOMIC_ACQUIRE) != NULL) {
    return;
  }
  /* Never hold g_main_looper_mu across JNI calls inside jni_is_main_thread(). */
  if (!jni_is_main_thread()) {
    return;
  }
  l = ALooper_forThread();
  if (l == NULL) {
    return;
  }
  pthread_mutex_lock(&g_main_looper_mu);
  if (__atomic_load_n(&g_main_looper, __ATOMIC_RELAXED) == NULL) {
    ALooper_acquire(l);
    __atomic_store_n(&g_main_looper, l, __ATOMIC_RELEASE);
  }
  pthread_mutex_unlock(&g_main_looper_mu);
}

static ALooper *acquire_main_looper(void) {
  ALooper *l;
  jni_capture_main_looper();
  pthread_mutex_lock(&g_main_looper_mu);
  l = __atomic_load_n(&g_main_looper, __ATOMIC_ACQUIRE);
  if (l != NULL) {
    ALooper_acquire(l);
  }
  pthread_mutex_unlock(&g_main_looper_mu);
  return l;
}

extern void jni_call_box_complete(void *box);

#else

void jni_release_handler(int64_t bits) { release_handler(bits); }

int32_t jni_track_native(void *env, void *owner, void *ptr) {
  (void)env;
  (void)owner;
  (void)ptr;
  return 0;
}

void *jni_new_proxy(int64_t handle, void **classes, int32_t n) {
  (void)handle;
  (void)classes;
  (void)n;
  return NULL;
}

void *jni_new_proxy_sig(int64_t handle, void **classes, int32_t n) {
  (void)handle;
  (void)classes;
  (void)n;
  return NULL;
}

void jni_post_main(void *task) { (void)task; }

void *jni_main_handler_new(void) { return NULL; }

int32_t jni_handler_post_delayed(void *handler_obj, void *task,
                                 int64_t delay_ms) {
  (void)handler_obj;
  (void)task;
  (void)delay_ms;
  return 0;
}

void jni_handler_remove_callbacks(void *handler_obj, void *task) {
  (void)handler_obj;
  (void)task;
}

static void host_weak_finalize(void *p) { (void)p; }

void *jni_weak_new(void *obj) {
  void **box;
  (void)obj;
  /* Always return a valid GC external object for non-#external JWeak. */
  box = (void **)moonbit_make_external_object(host_weak_finalize, sizeof(void *));
  *box = NULL;
  return box;
}

void *jni_weak_upgrade(void *weak) {
  (void)weak;
  return NULL;
}

int32_t jni_weak_cleared(void *weak) {
  (void)weak;
  return 1;
}

#if defined(__APPLE__)
int32_t jni_is_main_thread(void) { return pthread_main_np() != 0 ? 1 : 0; }
#else
static pthread_t g_host_main_thread;
__attribute__((constructor)) static void jni_capture_host_main(void) {
  g_host_main_thread = pthread_self();
}
int32_t jni_is_main_thread(void) {
  return pthread_equal(pthread_self(), g_host_main_thread) ? 1 : 0;
}
#endif

static void *async_spawn_thread(void *arg) {
  jni_spawn_ctx_t *ctx = (jni_spawn_ctx_t *)arg;
  jni_fire_fn invoke;
  void *closure;
  void *box_state;
  int32_t gil_acq;
  if (ctx == NULL) {
    return NULL;
  }
  invoke = ctx->invoke;
  closure = ctx->closure;
  box_state = ctx->box_state;
  free(ctx);
  gil_acq = jni_gil_hold();
  if (invoke != NULL) {
    invoke(closure);
  }
  if (closure != NULL) {
    moonbit_decref(closure);
  }
  jni_gil_unhold(gil_acq);
  if (box_state != NULL) {
    jni_call_box_complete_state(box_state);
    jni_async_wake();
  }
  jni_gil_source_dec();
  return NULL;
}

void jni_async_poll(int32_t timeout_ms) {
  int32_t token = jni_gil_release();
  wait_wake(timeout_ms);
  jni_gil_restore(token);
}

#endif

/* Blocking wait for a CallBox (JNI/host GIL released): 1 once complete. */
extern int32_t jni_call_box_arm(void *p, uint64_t fd);
extern void jni_call_box_disarm(void *p);
extern int32_t jni_call_box_is_ready(void *p);

static int64_t mono_now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000LL + (int64_t)(ts.tv_nsec / 1000000LL);
}

int32_t jni_call_box_wait_ms(void *box, int32_t timeout_ms) {
  int fds[2];
  int fl;
  int32_t ready;
  int32_t token;
  struct pollfd pfd;
  if (jni_call_box_is_ready(box)) {
    return 1;
  }
  if (pipe(fds) != 0) {
    return jni_call_box_is_ready(box);
  }
  fl = fcntl(fds[0], F_GETFD);
  if (fl >= 0) (void)fcntl(fds[0], F_SETFD, fl | FD_CLOEXEC);
  fl = fcntl(fds[1], F_GETFD);
  if (fl >= 0) (void)fcntl(fds[1], F_SETFD, fl | FD_CLOEXEC);
  token = jni_gil_release();
  if (jni_call_box_arm(box, (uint64_t)(uint32_t)fds[1]) == 0) {
    int64_t deadline = timeout_ms > 0 ? (mono_now_ms() + (int64_t)timeout_ms) : 0;
    int32_t rem = timeout_ms;
    pfd.fd = fds[0];
    pfd.events = POLLIN;
    for (;;) {
      int pr = poll(&pfd, 1, rem);
      if (pr < 0 && errno == EINTR) {
        if (timeout_ms > 0) {
          int64_t left = deadline - mono_now_ms();
          if (left <= 0) {
            break;
          }
          rem = left > INT32_MAX ? INT32_MAX : (int32_t)left;
        }
        continue;
      }
      break;
    }
  }
  jni_call_box_disarm(box);
  jni_gil_restore(token);
  close(fds[0]);
  close(fds[1]);
  ready = jni_call_box_is_ready(box);
  return ready;
}

/* Lock-free main-loop waker for cross-thread foreign callbacks. */
typedef void (*jni_waker_fn)(void *box);

typedef struct jni_waker_state {
  _Atomic int32_t refs;
  _Atomic int32_t active;
  _Atomic int32_t pending;
  _Atomic int32_t efd;
  jni_waker_fn invoke;
  void *box;
#ifdef __ANDROID__
  ALooper *looper;
  _Atomic int32_t looper_ref_owned;
#else
  struct jni_waker_state *next;
#endif
} jni_waker_state_t;

typedef struct {
  jni_waker_state_t *st;
} jni_waker_obj_t;

static void waker_state_retain(jni_waker_state_t *st) {
  atomic_fetch_add_explicit(&st->refs, 1, memory_order_relaxed);
}

static int waker_state_try_retain(jni_waker_state_t *st) {
  int32_t cur = atomic_load_explicit(&st->refs, memory_order_relaxed);
  while (cur > 0) {
    if (atomic_compare_exchange_weak_explicit(
            &st->refs, &cur, cur + 1, memory_order_acq_rel,
            memory_order_relaxed)) {
      return 1;
    }
  }
  return 0;
}

static void waker_state_release(jni_waker_state_t *st) {
  if (atomic_fetch_sub_explicit(&st->refs, 1, memory_order_acq_rel) == 1) {
#ifdef __ANDROID__
    int fd = atomic_exchange_explicit(&st->efd, -1, memory_order_acq_rel);
    if (fd >= 0) {
      close(fd);
    }
    if (st->looper != NULL) {
      ALooper_release(st->looper);
      st->looper = NULL;
    }
#endif
    free(st);
  }
}

#ifndef __ANDROID__
static pthread_mutex_t g_host_wakers_mu = PTHREAD_MUTEX_INITIALIZER;
static jni_waker_state_t *g_host_wakers = NULL;

static void host_waker_unlink(jni_waker_state_t *st) {
  jni_waker_state_t **cur;
  pthread_mutex_lock(&g_host_wakers_mu);
  cur = &g_host_wakers;
  while (*cur != NULL) {
    if (*cur == st) {
      *cur = st->next;
      st->next = NULL;
      break;
    }
    cur = &(*cur)->next;
  }
  pthread_mutex_unlock(&g_host_wakers_mu);
}
#endif

static void waker_close_state(jni_waker_state_t *st) {
  int release_reg = 0;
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
#ifdef __ANDROID__
  {
    /* Keep efd open until refs == 0 so concurrent wake_raw() cannot write into
     * a reused FD. Remove from ALooper synchronously only on the looper's own
     * thread; otherwise signal efd so waker_looper_cb removes it on the main
     * thread without racing an in-flight Looper::pollInner dispatch. */
    ALooper *looper = st->looper;
    int fd = atomic_load_explicit(&st->efd, memory_order_acquire);
    if (looper != NULL) {
      if (ALooper_forThread() == looper) {
        if (fd >= 0) {
          ALooper_removeFd(looper, fd);
        }
        if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                     memory_order_acq_rel) == 1) {
          release_reg = 1;
        }
      } else if (fd >= 0) {
        uint64_t one = 1;
        (void)write(fd, &one, sizeof(one));
      }
    }
  }
#else
  host_waker_unlink(st);
  release_reg = 1;
#endif
  if (release_reg) {
    waker_state_release(st);
  }
}

static void waker_finalize(void *p) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)p;
  if (obj != NULL && obj->st != NULL) {
    jni_waker_state_t *st = obj->st;
    obj->st = NULL;
    waker_close_state(st);
    waker_state_release(st);
  }
}

#ifdef __ANDROID__
static int waker_looper_cb(int fd, int events, void *data) {
  jni_waker_state_t *st = (jni_waker_state_t *)data;
  uint64_t val;
  (void)events;
  if (st == NULL) {
    return 0;
  }
  waker_state_retain(st);
  while (read(fd, &val, sizeof(val)) > 0) {
  }
  atomic_store_explicit(&st->pending, 0, memory_order_release);
  if (atomic_load_explicit(&st->active, memory_order_acquire) != 0) {
    jni_main_only_check("MainLoopWaker");
    JNI_GIL_HOLD_SCOPE;
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0 &&
        st->invoke != NULL && st->box != NULL) {
      void *box = st->box;
      jni_waker_fn invoke = st->invoke;
      moonbit_incref(box);
      invoke(box);
      moonbit_decref(box);
    }
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    if (st->looper != NULL) {
      ALooper_removeFd(st->looper, fd);
    }
    if (atomic_exchange_explicit(&st->looper_ref_owned, 0,
                                 memory_order_acq_rel) == 1) {
      waker_state_release(st);
    }
    waker_state_release(st);
    return 1;
  }
  waker_state_release(st);
  return 1;
}
#endif

/* MainLoopWaker is zero-GIL (mbt-objc2 0.9.1 / mbt-win32 / mbt-linux
 * alignment): wake / wake_raw / wake_raw_ptr only CAS `pending` and write 8
 * bytes to an eventfd registered on the main ALooper (no JNI, no MoonBit
 * heap/RC), and waker_looper_cb always runs on the main looper thread
 * (MainOnly-checked). The boxed handler is only incref'd/decref'd on MoonBit
 * threads (new / close / finalize / looper callback). So a waker registers NO
 * GIL source. */
MOONBIT_FFI_EXPORT
void *jni_waker_new(jni_waker_fn invoke, void *box) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)moonbit_make_external_object(
      waker_finalize, sizeof(jni_waker_obj_t));
  jni_waker_state_t *st = (jni_waker_state_t *)calloc(1, sizeof(jni_waker_state_t));
  obj->st = NULL;
  if (st == NULL) {
    return obj;
  }
  atomic_init(&st->refs, 1);
  atomic_init(&st->active, 0);
  atomic_init(&st->pending, 0);
  atomic_init(&st->efd, -1);
  st->invoke = invoke;
  st->box = NULL;
#ifdef __ANDROID__
  atomic_init(&st->looper_ref_owned, 0);
  {
    ALooper *looper = acquire_main_looper();
    int efd = -1;
    if (looper != NULL) {
      efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    }
    if (looper != NULL && efd >= 0 && box != NULL) {
      moonbit_incref(box);
      st->box = box;
      atomic_store_explicit(&st->efd, efd, memory_order_release);
      atomic_store_explicit(&st->active, 1, memory_order_release);
      waker_state_retain(st);
      atomic_store_explicit(&st->looper_ref_owned, 1, memory_order_release);
      st->looper = looper;
      if (ALooper_addFd(looper, efd, ALOOPER_POLL_CALLBACK, ALOOPER_EVENT_INPUT,
                        waker_looper_cb, st) == -1) {
        st->looper = NULL;
        atomic_store_explicit(&st->looper_ref_owned, 0, memory_order_release);
        waker_state_release(st);
        atomic_store_explicit(&st->active, 0, memory_order_release);
        atomic_store_explicit(&st->efd, -1, memory_order_release);
        close(efd);
        ALooper_release(looper);
        st->box = NULL;
        moonbit_decref(box);
      }
    } else {
      if (efd >= 0) {
        close(efd);
      }
      if (looper != NULL) {
        ALooper_release(looper);
      }
    }
  }
#else
  if (box != NULL) {
    moonbit_incref(box);
    st->box = box;
    atomic_store_explicit(&st->active, 1, memory_order_release);
    waker_state_retain(st);
    pthread_mutex_lock(&g_host_wakers_mu);
    st->next = g_host_wakers;
    g_host_wakers = st;
    pthread_mutex_unlock(&g_host_wakers_mu);
  }
#endif
  obj->st = st;
  return obj;
}

static void waker_wake_state(jni_waker_state_t *st) {
  int32_t expected = 0;
  if (st == NULL) {
    return;
  }
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    return;
  }
  if (atomic_compare_exchange_strong_explicit(
          &st->pending, &expected, 1,
          memory_order_acq_rel, memory_order_acquire)) {
#ifdef __ANDROID__
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0) {
      int fd = atomic_load_explicit(&st->efd, memory_order_acquire);
      if (fd >= 0) {
        uint64_t one = 1;
        (void)write(fd, &one, sizeof(one));
      }
    }
#endif
  }
}

/* Pure lock-free wake: NO JNI, NO JniRuntime GIL, NO MoonBit heap allocation.
 * For cross-thread/foreign threads, retain a raw handle via jni_waker_retain_raw
 * on the MoonBit thread and call jni_waker_wake_raw / jni_waker_release_raw. */
MOONBIT_FFI_EXPORT
void jni_waker_wake(void *p) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)p;
  jni_waker_state_t *st;
  if (obj == NULL || obj->st == NULL) {
    return;
  }
  st = obj->st;
  if (!waker_state_try_retain(st)) {
    return;
  }
  waker_wake_state(st);
  waker_state_release(st);
}

MOONBIT_FFI_EXPORT
uint64_t jni_waker_retain_raw(void *p) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)p;
  jni_waker_state_t *st;
  if (obj == NULL || obj->st == NULL) {
    return 0;
  }
  st = obj->st;
  if (atomic_load_explicit(&st->active, memory_order_acquire) == 0) {
    return 0;
  }
  if (!waker_state_try_retain(st)) {
    return 0;
  }
  return (uint64_t)(uintptr_t)st;
}

MOONBIT_FFI_EXPORT
void jni_waker_release_raw(uint64_t raw) {
  if (raw != 0) {
    waker_state_release((jni_waker_state_t *)(uintptr_t)raw);
  }
}

MOONBIT_FFI_EXPORT
void jni_waker_wake_raw(uint64_t raw) {
  if (raw != 0) {
    waker_wake_state((jni_waker_state_t *)(uintptr_t)raw);
  }
}

/* `void (*)(void *)` trampoline matching hermes `mbt_hermes_set_wakeup_raw`
 * (user data = a jni_waker_retain_raw handle). Safe from any thread. */
MOONBIT_FFI_EXPORT
void jni_waker_wake_raw_ptr(void *raw_addr) {
  if (raw_addr != NULL) {
    waker_wake_state((jni_waker_state_t *)raw_addr);
  }
}

MOONBIT_FFI_EXPORT
uint64_t jni_waker_wake_raw_fn_addr(void) {
  return (uint64_t)(uintptr_t)&jni_waker_wake_raw_ptr;
}

MOONBIT_FFI_EXPORT
int32_t jni_waker_is_active(void *p) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)p;
  if (obj == NULL || obj->st == NULL) {
    return 0;
  }
  return atomic_load_explicit(&obj->st->active, memory_order_acquire) != 0 ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void jni_waker_close(void *p) {
  jni_waker_obj_t *obj = (jni_waker_obj_t *)p;
  if (obj != NULL && obj->st != NULL) {
    waker_close_state(obj->st);
  }
}

MOONBIT_FFI_EXPORT
int32_t jni_waker_drain_host(void) {
#ifdef __ANDROID__
  return 0;
#else
  jni_waker_state_t **snap = NULL;
  size_t count = 0;
  size_t cap = 0;
  jni_waker_state_t *cur;
  int32_t fired = 0;
  size_t i;
  pthread_mutex_lock(&g_host_wakers_mu);
  for (cur = g_host_wakers; cur != NULL; cur = cur->next) {
    if (count == cap) {
      size_t next_cap = cap == 0 ? 8 : cap * 2;
      jni_waker_state_t **grown = (jni_waker_state_t **)realloc(
          snap, next_cap * sizeof(jni_waker_state_t *));
      if (grown == NULL) {
        break;
      }
      snap = grown;
      cap = next_cap;
    }
    waker_state_retain(cur);
    snap[count++] = cur;
  }
  pthread_mutex_unlock(&g_host_wakers_mu);
  for (i = 0; i < count; i++) {
    jni_waker_state_t *st = snap[i];
    if (atomic_load_explicit(&st->active, memory_order_acquire) != 0 &&
        atomic_exchange_explicit(&st->pending, 0, memory_order_acq_rel) != 0) {
      if (st->invoke != NULL && st->box != NULL) {
        void *box = st->box;
        jni_waker_fn invoke = st->invoke;
        moonbit_incref(box);
        invoke(box);
        moonbit_decref(box);
        fired += 1;
      }
    }
    waker_state_release(st);
  }
  free(snap);
  return fired;
#endif
}

typedef struct {
  uint64_t raw;
  int32_t iters;
} jni_waker_race_arg_t;

static void *waker_race_worker(void *arg) {
  jni_waker_race_arg_t *a = (jni_waker_race_arg_t *)arg;
  int32_t i;
  for (i = 0; i < a->iters; i++) {
    jni_waker_wake_raw(a->raw);
  }
  jni_waker_release_raw(a->raw);
  free(a);
  return NULL;
}

MOONBIT_FFI_EXPORT
int32_t jni_test_waker_race(void *waker_obj, int32_t iters) {
  uint64_t r1 = jni_waker_retain_raw(waker_obj);
  uint64_t r2 = jni_waker_retain_raw(waker_obj);
  jni_waker_race_arg_t *a1;
  jni_waker_race_arg_t *a2;
  pthread_t t1;
  pthread_t t2;
  int ok1 = 0;
  int ok2 = 0;
  if (r1 == 0 || r2 == 0 || iters <= 0) {
    jni_waker_release_raw(r1);
    jni_waker_release_raw(r2);
    return 0;
  }
  a1 = (jni_waker_race_arg_t *)malloc(sizeof(jni_waker_race_arg_t));
  a2 = (jni_waker_race_arg_t *)malloc(sizeof(jni_waker_race_arg_t));
  if (a1 == NULL || a2 == NULL) {
    free(a1);
    free(a2);
    jni_waker_release_raw(r1);
    jni_waker_release_raw(r2);
    return 0;
  }
  a1->raw = r1;
  a1->iters = iters;
  a2->raw = r2;
  a2->iters = iters;
  if (pthread_create(&t1, NULL, waker_race_worker, a1) == 0) {
    ok1 = 1;
  } else {
    jni_waker_release_raw(r1);
    free(a1);
  }
  if (pthread_create(&t2, NULL, waker_race_worker, a2) == 0) {
    ok2 = 1;
  } else {
    jni_waker_release_raw(r2);
    free(a2);
  }
  /* Close concurrently while workers hammer wake_raw. */
  jni_waker_close(waker_obj);
  if (ok1) {
    pthread_join(t1, NULL);
  }
  if (ok2) {
    pthread_join(t2, NULL);
  }
  return (ok1 && ok2 && jni_waker_is_active(waker_obj) == 0) ? 1 : 0;
}

#ifndef __ANDROID__
extern uint64_t jni_call_box_retain_raw(void *p);
extern void jni_call_box_complete_raw(uint64_t raw);
extern void jni_call_box_release_raw(uint64_t raw);

static void *host_gil_completer(void *arg) {
  uint64_t raw = (uint64_t)(uintptr_t)arg;
  usleep(15 * 1000);
  {
    /* Acquire host GIL before completing: deadlocks if wait_ms kept GIL held. */
    int32_t g = jni_gil_hold();
    jni_call_box_complete_raw(raw);
    jni_gil_unhold(g);
  }
  jni_call_box_release_raw(raw);
  return NULL;
}
#endif

MOONBIT_FFI_EXPORT
int32_t jni_test_host_callbox_wait_gil(void *box_obj) {
#ifdef __ANDROID__
  (void)box_obj;
  return 1;
#else
  uint64_t raw = jni_call_box_retain_raw(box_obj);
  pthread_t thr;
  int32_t g;
  int32_t woke;
  if (raw == 0) {
    return 0;
  }
  g = jni_gil_hold();
  if (pthread_create(&thr, NULL, host_gil_completer, (void *)(uintptr_t)raw) !=
      0) {
    jni_gil_unhold(g);
    jni_call_box_release_raw(raw);
    return 0;
  }
  woke = jni_call_box_wait_ms(box_obj, 2000);
  jni_gil_unhold(g);
  pthread_join(thr, NULL);
  return woke == 1 ? 1 : 0;
#endif
}
/* --- MainOnly affinity ----------------------------------------------------
 * MainOnly callbacks (MainLoopWaker, and Choreographer / ALooper fd / sensor
 * callbacks registered from the main looper thread) hold no GIL source: they
 * always fire on the main looper thread, where MoonBit runs unlocked while no
 * source is live. If one ever fires elsewhere with no live source, count it
 * (and abort with JNI_AFFINITY_ABORT=1). With a live source the regular GIL
 * protocol already serializes it, so it is not a violation. */
static _Atomic int64_t g_jni_affinity_violations = 0;
static _Atomic int32_t g_jni_affinity_abort = -1;

#ifdef __ANDROID__
int32_t jni_on_main_looper_thread(void) {
  ALooper *main_l = __atomic_load_n(&g_main_looper, __ATOMIC_ACQUIRE);
  return (main_l != NULL && ALooper_forThread() == main_l) ? 1 : 0;
}
#else
int32_t jni_on_main_looper_thread(void) { return 0; }
#endif

void jni_main_only_check(const char *what) {
#ifdef __ANDROID__
  int32_t st;
  if (jni_on_main_looper_thread() || jni_gil_source_count() > 0) {
    return;
  }
  atomic_fetch_add_explicit(&g_jni_affinity_violations, 1,
                            memory_order_relaxed);
  st = atomic_load_explicit(&g_jni_affinity_abort, memory_order_relaxed);
  if (st < 0) {
    const char *env = getenv("JNI_AFFINITY_ABORT");
    st = (env != NULL && env[0] == '1' && env[1] == '\0') ? 1 : 0;
    atomic_store_explicit(&g_jni_affinity_abort, st, memory_order_relaxed);
  }
  if (st) {
    fprintf(stderr,
            "jni: fatal: MainOnly callback (%s) ran off the main looper thread "
            "with no GIL source (JNI_AFFINITY_ABORT=1)\n",
            what);
    fflush(stderr);
    abort();
  }
#else
  (void)what;
  (void)g_jni_affinity_abort;
#endif
}

MOONBIT_FFI_EXPORT
int64_t jni_affinity_violations(void) {
  return atomic_load_explicit(&g_jni_affinity_violations, memory_order_acquire);
}
/* Test helper: invoke a raw `void (*)(void *)` wakeup hook `times` times
 * from a fresh pthread that never enters MoonBit, JNI, or the GIL. */
typedef struct {
  void (*fn)(void *);
  void *ud;
  int32_t times;
} jni_test_raw_hook_t;

static void *jni_test_raw_hook_thread(void *arg) {
  jni_test_raw_hook_t *h = (jni_test_raw_hook_t *)arg;
  for (int32_t i = 0; i < h->times; i++) {
    h->fn(h->ud);
  }
  return NULL;
}

MOONBIT_FFI_EXPORT
int32_t jni_test_call_raw_hook_on_thread(uint64_t fn_addr, uint64_t user_data,
                                         int32_t times) {
  jni_test_raw_hook_t h;
  pthread_t t;
  if (fn_addr == 0) {
    return -1;
  }
  h.fn = (void (*)(void *))(uintptr_t)fn_addr;
  h.ud = (void *)(uintptr_t)user_data;
  h.times = times;
  if (pthread_create(&t, NULL, jni_test_raw_hook_thread, &h) != 0) {
    return -1;
  }
  pthread_join(t, NULL);
  return 0;
}
