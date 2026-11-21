#ifdef __ANDROID__

#include <android/log.h>
#include <jni.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "moonbit.h"

extern void moonbit_init(void);
extern moonbit_string_t jni_mbt_bench(void);
extern void jni_env_enter(JNIEnv *env);
extern void jni_bind_app(JNIEnv *env, jobject context);
extern void jni_entry_exit(JNIEnv *env);
extern int32_t jni_gil_hold(void);
extern void jni_gil_unhold(int32_t acquired);
extern int32_t jni_gil_release(void);
extern void jni_gil_restore(int32_t token);
extern int32_t jni_bench_static_i(void *cls, void *method);

enum { BENCH_N = 1000000 };

static int64_t nsec_now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

int64_t jni_bench_now(void) { return nsec_now(); }

void jni_bench_nop(void) {}

void jni_bench_mark(void) {
  __android_log_print(ANDROID_LOG_INFO, "jni-bench", "spin");
}

/* Previous Args path: one slot FFI plus a memcpy into jvalue. Bench-only. */
static int32_t jni_old_static_i(JNIEnv *env, jclass cls, jmethodID method) {
  jvalue scratch;
  memset(&scratch, 0, sizeof(scratch));
  (void)scratch;
  return (*env)->CallStaticIntMethodA(env, cls, method, NULL);
}

static void jni_old_void_slot(JNIEnv *env, jobject recv, jmethodID method,
                              const uint8_t *buf) {
  jvalue storage;
  memcpy(&storage, buf, sizeof(storage));
  (*env)->CallVoidMethodA(env, recv, method, &storage);
}

static int64_t per_call(int64_t total) { return total / BENCH_N; }

static int64_t best_of(int rounds, int64_t (*once)(jclass, jmethodID),
                       jclass cls, jmethodID mid) {
  int64_t best = INT64_MAX;
  int r;
  for (r = 0; r < rounds; r++) {
    int64_t total = once(cls, mid);
    if (total < best) {
      best = total;
    }
  }
  return best;
}

static void log_line(const char *label, int64_t total) {
  __android_log_print(ANDROID_LOG_INFO, "jni-bench", "%s %lld", label,
                      (long long)per_call(total));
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

static int64_t time_a(JNIEnv *env, jclass cls, jmethodID mid) {
  int64_t start = nsec_now();
  int32_t i;
  for (i = 0; i < BENCH_N; i++) {
    g_sink += (*env)->CallStaticIntMethodA(env, cls, mid, NULL);
  }
  return nsec_now() - start;
}

static int64_t time_b(JNIEnv *env, jclass cls, jmethodID mid) {
  int64_t start = nsec_now();
  int32_t i;
  for (i = 0; i < BENCH_N; i++) {
    int32_t token = jni_gil_release();
    g_sink += (*env)->CallStaticIntMethodA(env, cls, mid, NULL);
    jni_gil_restore(token);
  }
  return nsec_now() - start;
}

static int64_t time_c(jclass cls, jmethodID mid) {
  int64_t start = nsec_now();
  int32_t i;
  for (i = 0; i < BENCH_N; i++) {
    g_sink += jni_bench_static_i(cls, mid);
  }
  return nsec_now() - start;
}

static void bench_c_layers(JNIEnv *env) {
  jclass cls = (*env)->FindClass(env, "research/mbt/bench/Probe");
  jmethodID mid = (*env)->GetStaticMethodID(env, cls, "value", "()I");
  int64_t best;
  int r;
  best = INT64_MAX;
  for (r = 0; r < 5; r++) {
    int64_t total = time_a(env, cls, mid);
    if (total < best) best = total;
  }
  log_line("a bare CallStaticIntMethodA", best);
  best = INT64_MAX;
  for (r = 0; r < 5; r++) {
    int64_t total = time_b(env, cls, mid);
    if (total < best) best = total;
  }
  log_line("b plus GIL release/restore", best);
  log_line("c plus java_enter and ExceptionCheck", best_of(5, time_c, cls, mid));
  __android_log_print(ANDROID_LOG_INFO, "jni-bench", "c sink %d", g_sink);
  (void)jni_old_static_i;
  (void)jni_old_void_slot;
}

JNIEXPORT void JNICALL
Java_research_mbt_bench_MainActivity_run(JNIEnv *env, jobject thiz) {
  int32_t gil;
  static int inited = 0;
  jni_env_enter(env);
  jni_bind_app(env, thiz);
  if (!inited) {
    moonbit_init();
    inited = 1;
  }
  gil = jni_gil_hold();
  bench_c_layers(env);
  log_utf16(jni_mbt_bench());
  jni_gil_unhold(gil);
  jni_entry_exit(env);
}

#else

/* Host `moon test` links this package. The bench itself runs on Android. */
#include <stdint.h>

int64_t jni_bench_now(void) { return 0; }

void jni_bench_nop(void) {}

void jni_bench_mark(void) {}

#endif
