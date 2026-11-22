#ifdef __ANDROID__

#include <android/log.h>
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include "moonbit.h"

extern void moonbit_init(void);
extern moonbit_string_t jni_mbt_bench(int32_t iters);
extern void jni_env_enter(JNIEnv *env);
extern void jni_bind_app(JNIEnv *env, jobject context);
extern void jni_entry_exit(JNIEnv *env);
extern int32_t jni_gil_hold(void);
extern void jni_gil_unhold(int32_t acquired);
extern int32_t jni_gil_release(void);
extern void jni_gil_restore(int32_t token);
extern int32_t jni_bench_static_i(void *cls, void *method);

static int64_t nsec_now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

int64_t jni_bench_now(void) { return nsec_now(); }

void jni_bench_nop(void) {}

/* "<label> <ns per op, one decimal>" */
static void log_tenths(const char *label, int64_t total, int32_t n) {
  int64_t tenths = total * 10 / (n > 0 ? n : 1);
  __android_log_print(ANDROID_LOG_INFO, "jni-bench", "%s %lld.%lld", label,
                      (long long)(tenths / 10), (long long)(tenths % 10));
}

static void log_utf16(moonbit_string_t text) {
  int32_t n = Moonbit_array_length(text);
  char buf[240];
  int k = 0;
  int32_t i;
  for (i = 0; i < n; i++) {
    uint16_t ch = text[i];
    if (ch == '\n' || k == (int)sizeof(buf) - 1) {
      buf[k] = 0;
      if (k > 0) {
        __android_log_print(ANDROID_LOG_INFO, "jni-bench", "%s", buf);
      }
      k = 0;
      if (ch == '\n') {
        continue;
      }
    }
    if (ch < 128) {
      buf[k++] = (char)ch;
    }
  }
  if (k > 0) {
    buf[k] = 0;
    __android_log_print(ANDROID_LOG_INFO, "jni-bench", "%s", buf);
  }
}

static int32_t g_sink;

/* The C layers under one MemberCell call, each timed best of three. */
enum { LAYER_BARE, LAYER_GIL, LAYER_ENTER, GIL_PAIR, GIL_HOLD_PAIR };

static int64_t time_layer(int which, JNIEnv *env, jclass cls, jmethodID mid,
                          int32_t n) {
  int64_t start = nsec_now();
  int32_t i;
  switch (which) {
    case LAYER_BARE:
      for (i = 0; i < n; i++) {
        g_sink += (*env)->CallStaticIntMethodA(env, cls, mid, NULL);
      }
      break;
    case LAYER_GIL:
      for (i = 0; i < n; i++) {
        int32_t token = jni_gil_release();
        g_sink += (*env)->CallStaticIntMethodA(env, cls, mid, NULL);
        jni_gil_restore(token);
      }
      break;
    case LAYER_ENTER:
      for (i = 0; i < n; i++) {
        g_sink += jni_bench_static_i(cls, mid);
      }
      break;
    case GIL_PAIR:
      for (i = 0; i < n; i++) {
        jni_gil_restore(jni_gil_release());
      }
      break;
    default:
      for (i = 0; i < n; i++) {
        int32_t token = jni_gil_hold();
        jni_gil_unhold(token);
      }
      break;
  }
  return nsec_now() - start;
}

static void bench_c_layers(JNIEnv *env, int32_t n, const char *suffix) {
  static const char *labels[] = {
      "c.bare CallStaticIntMethodA", "c.plus_gil_release_restore",
      "c.plus_java_enter_exception_check", "gil.release_restore_pair",
      "gil.hold_unhold_pair"};
  jclass cls = (*env)->FindClass(env, "research/mbt/bench/Probe");
  jmethodID mid = (*env)->GetStaticMethodID(env, cls, "value", "()I");
  char label[96];
  int which;
  for (which = LAYER_BARE; which <= GIL_HOLD_PAIR; which++) {
    int64_t best = INT64_MAX;
    int r;
    for (r = 0; r < 3; r++) {
      int64_t total = time_layer(which, env, cls, mid, n);
      if (total < best) best = total;
    }
    snprintf(label, sizeof(label), "%s%s", labels[which], suffix);
    log_tenths(label, best, n);
  }
  (*env)->DeleteLocalRef(env, cls);
}

JNIEXPORT void JNICALL
Java_research_mbt_bench_MainActivity_run(JNIEnv *env, jobject thiz,
                                         jint iters) {
  int32_t gil;
  static int inited = 0;
  jni_env_enter(env);
  jni_bind_app(env, thiz);
  if (!inited) {
    moonbit_init();
    inited = 1;
  }
  gil = jni_gil_hold();
  bench_c_layers(env, iters, "");
  log_utf16(jni_mbt_bench(iters));
  /* The MoonBit run left callbacks alive, so the GIL is now in use. */
  bench_c_layers(env, iters, " gil-on");
  __android_log_print(ANDROID_LOG_INFO, "jni-bench", "c.sink %d", g_sink);
  jni_gil_unhold(gil);
  jni_entry_exit(env);
}

#else

/* Host `moon test` links this package. The bench itself runs on Android. */
#include <stdint.h>

int64_t jni_bench_now(void) { return 0; }

void jni_bench_nop(void) {}

#endif