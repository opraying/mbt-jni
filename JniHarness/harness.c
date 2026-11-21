#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "moonbit.h"

typedef void (*jni_fn)(void *closure);

static jni_fn g_fire_invoke;
static void *g_fire_closure;
static jni_fn g_drive_invoke;
static void *g_drive_closure;
static int32_t g_wait_done;
static int32_t g_ui_ran;
static int32_t g_waiting;

extern void jni_gil_source_inc(void);

void jni_set_fire(jni_fn invoke, void *closure) {
  if (g_fire_closure == NULL && closure != NULL) {
    jni_gil_source_inc();
  }
  if (closure != NULL) {
    moonbit_incref(closure);
  }
  g_fire_invoke = invoke;
  g_fire_closure = closure;
}

void jni_set_drive(jni_fn invoke, void *closure) {
  if (g_drive_closure == NULL && closure != NULL) {
    jni_gil_source_inc();
  }
  if (closure != NULL) {
    moonbit_incref(closure);
  }
  g_drive_invoke = invoke;
  g_drive_closure = closure;
}

int64_t jni_rss_kb(void) {
#ifdef __ANDROID__
  FILE *f = fopen("/proc/self/status", "r");
  char line[256];
  int64_t kb = 0;
  if (f == NULL) {
    return 0;
  }
  while (fgets(line, sizeof(line), f) != NULL) {
    if (strncmp(line, "VmRSS:", 6) == 0) {
      kb = strtoll(line + 6, NULL, 10);
      break;
    }
  }
  fclose(f);
  return kb;
#else
  return 0;
#endif
}

void jni_wait_mark_done(void) { __atomic_store_n(&g_wait_done, 1, __ATOMIC_RELEASE); }

int32_t jni_wait_finished(void) {
  return __atomic_load_n(&g_wait_done, __ATOMIC_ACQUIRE);
}

void jni_mark_waiting(void) { __atomic_store_n(&g_waiting, 1, __ATOMIC_RELEASE); }

void jni_ui_flag_set(void) { __atomic_store_n(&g_ui_ran, 1, __ATOMIC_RELEASE); }

#ifdef __ANDROID__

#include <android/looper.h>
#include <jni.h>

#include "../JniRuntime/runtime.h"

extern void jni_call_box_complete(void *box);
extern void jni_post_main(void *task);

void jni_fire_from_foreign(void) {
  JNI_GIL_HOLD_SCOPE;
  if (g_fire_invoke != NULL) {
    g_fire_invoke(g_fire_closure);
  }
}

static jobject loader_of(void) { return (jobject)jni_app_loader(); }

static jclass load_class(JNIEnv *env, const char *slash, const char *dotted) {
  jclass cls = NULL;
  jobject loader = loader_of();
  if (loader != NULL) {
    jclass loader_cls = (*env)->GetObjectClass(env, loader);
    jmethodID mid = (*env)->GetMethodID(
        env, loader_cls, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
    jstring name = (*env)->NewStringUTF(env, dotted);
    cls = (jclass)(*env)->CallObjectMethod(env, loader, mid, name);
    (*env)->DeleteLocalRef(env, name);
    (*env)->DeleteLocalRef(env, loader_cls);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      cls = NULL;
    }
  }
  if (cls == NULL) {
    cls = (*env)->FindClass(env, slash);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      return NULL;
    }
  }
  return cls;
}

static void *drive_thread(void *ignored) {
  (void)ignored;
  {
    JNI_GIL_HOLD_SCOPE;
    if (g_drive_invoke != NULL) {
      g_drive_invoke(g_drive_closure);
    } else {
      jni_wait_mark_done();
    }
  }
  return NULL;
}

int32_t jni_drive_wait(void *box) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass probe;
  jmethodID start;
  jmethodID later;
  jmethodID ticks;
  int32_t before;
  int32_t after;
  int32_t token;
  pthread_t thread;
  if (env == NULL) {
    return 0;
  }
  __atomic_store_n(&g_wait_done, 0, __ATOMIC_RELEASE);
  probe = load_class(env, "research/mbt/testharness/Probe",
                     "research.mbt.testharness.Probe");
  if (probe == NULL) {
    return 0;
  }
  start = (*env)->GetStaticMethodID(env, probe, "startTicks", "()V");
  later = (*env)->GetStaticMethodID(env, probe, "completeBoxLater", "(J)V");
  ticks = (*env)->GetStaticMethodID(env, probe, "tickCount", "()I");
  token = jni_gil_release();
  (*env)->CallStaticVoidMethod(env, probe, start);
  before = (*env)->CallStaticIntMethod(env, probe, ticks);
  if (pthread_create(&thread, NULL, drive_thread, NULL) != 0) {
    jni_gil_restore(token);
    (*env)->DeleteLocalRef(env, probe);
    return 0;
  }
  pthread_detach(thread);
  (*env)->CallStaticVoidMethod(env, probe, later, (jlong)(intptr_t)box);
  {
    struct timespec ts;
    int64_t start_ns;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    start_ns = (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
    while (!jni_wait_finished()) {
      int64_t now;
      clock_gettime(CLOCK_MONOTONIC, &ts);
      now = (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
      if (now - start_ns > 1500000000LL) {
        break;
      }
      usleep(20 * 1000);
    }
  }
  after = (*env)->CallStaticIntMethod(env, probe, ticks);
  (*env)->DeleteLocalRef(env, probe);
  jni_gil_restore(token);
  return after - before;
}

void jni_pump(int32_t timeout_ms) { ALooper_pollOnce(timeout_ms, NULL, NULL, NULL); }

int32_t jni_is_main_looper(void) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass looper;
  jmethodID mine;
  jmethodID main_id;
  jobject a;
  jobject b;
  int same;
  if (env == NULL) {
    return 0;
  }
  looper = (*env)->FindClass(env, "android/os/Looper");
  mine = (*env)->GetStaticMethodID(env, looper, "myLooper", "()Landroid/os/Looper;");
  main_id = (*env)->GetStaticMethodID(env, looper, "getMainLooper",
                                      "()Landroid/os/Looper;");
  a = (*env)->CallStaticObjectMethod(env, looper, mine);
  b = (*env)->CallStaticObjectMethod(env, looper, main_id);
  same = a != NULL && (*env)->IsSameObject(env, a, b);
  if (a != NULL) {
    (*env)->DeleteLocalRef(env, a);
  }
  if (b != NULL) {
    (*env)->DeleteLocalRef(env, b);
  }
  (*env)->DeleteLocalRef(env, looper);
  return same ? 1 : 0;
}

void jni_java_gc(void) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass system;
  jclass runtime;
  jmethodID gc;
  jmethodID get_runtime;
  jobject rt;
  int32_t token;
  int i;
  if (env == NULL) {
    return;
  }
  system = (*env)->FindClass(env, "java/lang/System");
  runtime = (*env)->FindClass(env, "java/lang/Runtime");
  gc = (*env)->GetMethodID(env, runtime, "gc", "()V");
  get_runtime = (*env)->GetStaticMethodID(env, runtime, "getRuntime",
                                          "()Ljava/lang/Runtime;");
  token = jni_gil_release();
  for (i = 0; i < 3; i++) {
    rt = (*env)->CallStaticObjectMethod(env, runtime, get_runtime);
    (*env)->CallVoidMethod(env, rt, gc);
    (*env)->DeleteLocalRef(env, rt);
    (*env)->CallStaticVoidMethod(
        env, system,
        (*env)->GetStaticMethodID(env, system, "runFinalization", "()V"));
  }
  usleep(100 * 1000);
  jni_gil_restore(token);
  (*env)->DeleteLocalRef(env, system);
  (*env)->DeleteLocalRef(env, runtime);
}

void jni_sleep_ms(int32_t ms) {
  int32_t token = jni_gil_release();
  if (ms > 0) {
    usleep((useconds_t)ms * 1000);
  }
  jni_gil_restore(token);
}

int32_t jni_probe_ui_while_waiting(void *box, void *task) {
  int32_t token = jni_gil_release();
  int i;
  int32_t ok = 0;
  struct timespec ts;
  int64_t start_ns;
  int64_t now;
  __atomic_store_n(&g_ui_ran, 0, __ATOMIC_RELEASE);
  for (i = 0; i < 50 && !__atomic_load_n(&g_waiting, __ATOMIC_ACQUIRE); i++) {
    usleep(2 * 1000);
  }
  jni_post_main(task);
  clock_gettime(CLOCK_MONOTONIC, &ts);
  start_ns = (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
  for (;;) {
    if (__atomic_load_n(&g_ui_ran, __ATOMIC_ACQUIRE)) {
      ok = 1;
      break;
    }
    clock_gettime(CLOCK_MONOTONIC, &ts);
    now = (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
    if (now - start_ns >= 500000000LL) {
      break;
    }
    usleep(2 * 1000);
  }
  jni_call_box_complete(box);
  usleep(50 * 1000);
  jni_gil_restore(token);
  return ok;
}

#else

void jni_fire_from_foreign(void) {}

int32_t jni_drive_wait(void *box) {
  (void)box;
  return 0;
}

void jni_pump(int32_t timeout_ms) { (void)timeout_ms; }

int32_t jni_is_main_looper(void) { return 0; }

void jni_java_gc(void) {}

void jni_sleep_ms(int32_t ms) {
  if (ms > 0) {
    usleep((useconds_t)ms * 1000);
  }
}

int32_t jni_probe_ui_while_waiting(void *box, void *task) {
  (void)box;
  (void)task;
  return 0;
}

#endif
