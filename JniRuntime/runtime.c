/* Host moon test links this stub. JNI itself is Android-only (F6):
 * #cfg cannot wrap a statement, so the split is #ifdef __ANDROID__.
 * The host branch aborts if a Java call is actually reached. */
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "moonbit.h"
#include "jni_common.h"

int jni_bytes_to_cstr(moonbit_bytes_t b, char *stack_buf, size_t stack_cap,
                      char **out_heap, const char **out_ptr) {
  int32_t raw_len;
  size_t len;
  char *dst;
  *out_heap = NULL;
  *out_ptr = NULL;
  if (b == NULL) {
    return 0;
  }
  raw_len = (int32_t)Moonbit_array_length(b);
  if (raw_len < 0) {
    return 0;
  }
  len = (size_t)raw_len;
  if (len > 0 && b[len - 1] == 0) {
    len -= 1;
  }
  if (len > 0 && memchr(b, 0, len) != NULL) {
    return 0;
  }
  if (stack_buf != NULL && len + 1 <= stack_cap) {
    dst = stack_buf;
  } else {
    dst = (char *)malloc(len + 1);
    if (dst == NULL) {
      return 0;
    }
    *out_heap = dst;
  }
  if (len > 0) {
    memcpy(dst, b, len);
  }
  dst[len] = '\0';
  *out_ptr = dst;
  return 1;
}

typedef struct jni_dispose_node {
  void (*fn)(void *);
  void *ctx;
  struct jni_dispose_node *next;
} jni_dispose_node_t;

static pthread_mutex_t g_dispose_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_dispose_cv = PTHREAD_COND_INITIALIZER;
static pthread_cond_t g_dispose_idle_cv = PTHREAD_COND_INITIALIZER;
static jni_dispose_node_t *g_dispose_head = NULL;
static jni_dispose_node_t *g_dispose_tail = NULL;
static int g_dispose_started = 0;
static int g_dispose_in_flight = 0;

static void *jni_dispose_worker(void *arg) {
  (void)arg;
  for (;;) {
    jni_dispose_node_t *node;
    pthread_mutex_lock(&g_dispose_mu);
    while (g_dispose_head == NULL) {
      pthread_cond_wait(&g_dispose_cv, &g_dispose_mu);
    }
    node = g_dispose_head;
    g_dispose_head = node->next;
    if (g_dispose_head == NULL) {
      g_dispose_tail = NULL;
    }
    g_dispose_in_flight += 1;
    pthread_mutex_unlock(&g_dispose_mu);
    if (node->fn != NULL) {
      node->fn(node->ctx);
    }
    free(node);
    pthread_mutex_lock(&g_dispose_mu);
    g_dispose_in_flight -= 1;
    if (g_dispose_head == NULL && g_dispose_in_flight == 0) {
      pthread_cond_broadcast(&g_dispose_idle_cv);
    }
    pthread_mutex_unlock(&g_dispose_mu);
  }
  return NULL;
}

void jni_async_dispose_enqueue(void (*fn)(void *), void *ctx) {
  jni_dispose_node_t *node;
  if (fn == NULL) {
    return;
  }
  node = (jni_dispose_node_t *)malloc(sizeof(jni_dispose_node_t));
  if (node == NULL) {
    fn(ctx);
    return;
  }
  node->fn = fn;
  node->ctx = ctx;
  node->next = NULL;
  pthread_mutex_lock(&g_dispose_mu);
  if (!g_dispose_started) {
    pthread_t thr;
    if (pthread_create(&thr, NULL, jni_dispose_worker, NULL) == 0) {
      pthread_detach(thr);
      g_dispose_started = 1;
    } else {
      pthread_mutex_unlock(&g_dispose_mu);
      free(node);
      fn(ctx);
      return;
    }
  }
  if (g_dispose_tail != NULL) {
    g_dispose_tail->next = node;
  } else {
    g_dispose_head = node;
  }
  g_dispose_tail = node;
  pthread_cond_signal(&g_dispose_cv);
  pthread_mutex_unlock(&g_dispose_mu);
}

void jni_async_dispose_flush(void) {
  int32_t token = jni_gil_release();
  pthread_mutex_lock(&g_dispose_mu);
  while (g_dispose_head != NULL || g_dispose_in_flight > 0) {
    pthread_cond_wait(&g_dispose_idle_cv, &g_dispose_mu);
  }
  pthread_mutex_unlock(&g_dispose_mu);
  jni_gil_restore(token);
}

void mbt_jni_exit_process(int32_t code) { exit((int)code); }

/* Crash report path & async-signal-safe persistence shared by Android + host. */
static char g_crash_log_path[512];

static void jni_write_all_fd(int fd, const char *buf, size_t n) {
  size_t off = 0;
  while (off < n) {
    ssize_t w = write(fd, buf + off, n - off);
    if (w <= 0) {
      break;
    }
    off += (size_t)w;
  }
}

static void jni_write_json_escaped_fd(int fd, const char *s) {
  if (s == NULL) {
    return;
  }
  while (*s != '\0') {
    char c = *s++;
    if (c == '"' || c == '\\') {
      char esc[2] = { '\\', c };
      jni_write_all_fd(fd, esc, 2);
    } else if (c == '\n') {
      jni_write_all_fd(fd, "\\n", 2);
    } else if (c == '\r') {
      jni_write_all_fd(fd, "\\r", 2);
    } else if ((unsigned char)c >= 0x20) {
      jni_write_all_fd(fd, &c, 1);
    }
  }
}

void jni_write_crash_bytes(const char *data, int32_t len) {
  int fd;
  if (g_crash_log_path[0] == '\0' || data == NULL || len <= 0) {
    return;
  }
  fd = open(g_crash_log_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
  if (fd < 0) {
    return;
  }
  jni_write_all_fd(fd, data, (size_t)len);
  close(fd);
}

MOONBIT_FFI_EXPORT
void jni_set_crash_log_path(moonbit_bytes_t utf8_path, int32_t len) {
  int32_t blen;
  int32_t copy_len;
  if (utf8_path == NULL || len <= 0) {
    g_crash_log_path[0] = '\0';
    return;
  }
  blen = (int32_t)Moonbit_array_length(utf8_path);
  copy_len = len > blen ? blen : len;
  if (copy_len <= 0) {
    g_crash_log_path[0] = '\0';
    return;
  }
  if (copy_len >= (int32_t)sizeof(g_crash_log_path)) {
    copy_len = (int32_t)sizeof(g_crash_log_path) - 1;
  }
  if (memchr(utf8_path, 0, (size_t)copy_len) != NULL) {
    g_crash_log_path[0] = '\0';
    return;
  }
  memcpy(g_crash_log_path, (const char *)utf8_path, (size_t)copy_len);
  g_crash_log_path[copy_len] = '\0';
}

MOONBIT_FFI_EXPORT
void jni_write_java_crash(moonbit_bytes_t utf8_json, int32_t len) {
  int32_t blen;
  int32_t copy_len;
  if (utf8_json == NULL || len <= 0) {
    return;
  }
  blen = (int32_t)Moonbit_array_length(utf8_json);
  copy_len = len > blen ? blen : len;
  if (copy_len > 0) {
    jni_write_crash_bytes((const char *)utf8_json, copy_len);
  }
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t jni_take_crash_report(moonbit_bytes_t utf8_path, int32_t len) {
  char path[512];
  int fd;
  char buf[65536];
  size_t total = 0;
  int32_t blen;
  int32_t copy_len;
  moonbit_bytes_t out;
  if (utf8_path == NULL || len <= 0) {
    return moonbit_make_bytes(0, 0);
  }
  blen = (int32_t)Moonbit_array_length(utf8_path);
  copy_len = len > blen ? blen : len;
  if (copy_len <= 0) {
    return moonbit_make_bytes(0, 0);
  }
  if (copy_len >= (int32_t)sizeof(path)) {
    copy_len = (int32_t)sizeof(path) - 1;
  }
  if (memchr(utf8_path, 0, (size_t)copy_len) != NULL) {
    return moonbit_make_bytes(0, 0);
  }
  memcpy(path, (const char *)utf8_path, (size_t)copy_len);
  path[copy_len] = '\0';
  fd = open(path, O_RDONLY);
  if (fd < 0) {
    return moonbit_make_bytes(0, 0);
  }
  while (total < sizeof(buf)) {
    ssize_t r = read(fd, buf + total, sizeof(buf) - total);
    if (r <= 0) {
      break;
    }
    total += (size_t)r;
  }
  close(fd);
  (void)unlink(path);
  out = moonbit_make_bytes((int32_t)total, 0);
  if (total > 0) {
    memcpy((char *)out, buf, total);
  }
  return out;
}

#ifdef __ANDROID__

#include "runtime.h"

#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdatomic.h>
#include <android/log.h>
#include <dlfcn.h>
#include <unwind.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#if defined(MOONBIT_ALLOW_STACKTRACE)
static int32_t g_jni_calls;
static void jni_count_tick(void) { g_jni_calls++; }
int32_t jni_call_count(void) { return g_jni_calls; }
void jni_call_reset(void) { g_jni_calls = 0; }
#else
static void jni_count_tick(void) {}
int32_t jni_call_count(void) { return -1; }
void jni_call_reset(void) {}
#endif

#include "moonbit.h"

#include <android/api-level.h>
#include <sys/system_properties.h>

/* Build.VERSION.SDK_INT, cached: require_api runs in front of every binding
 * newer than min_sdk, so it must be a load and a compare. */
static int32_t g_device_api;

MOONBIT_FFI_EXPORT
int32_t jni_device_api(void) {
  int32_t level = __atomic_load_n(&g_device_api, __ATOMIC_RELAXED);
  if (level == 0) {
    level = android_get_device_api_level();
    if (level <= 0) {
      level = 1;
    }
    __atomic_store_n(&g_device_api, level, __ATOMIC_RELAXED);
  }
  return level;
}

/* Every jobject MoonBit stores is a global ref inside this payload.
 * The finalizer DeleteGlobalRef's it. Local refs never escape C:
 * JNI local frames die when the native method returns, so a GC
 * finalizer must not DeleteLocalRef (unlike objc_release). */
typedef struct {
  jobject obj;
} jni_object_t;

typedef struct {
  JNIEnv *env;
  int gil_held;
  int moonbit_depth;
  int failed;
  int is_short;
  int lookup_miss;
  jobject call_pending;
  jobject pending;
} jni_thread_t;

static JavaVM *g_vm;
static pthread_mutex_t g_gil = PTHREAD_MUTEX_INITIALIZER;
static _Atomic int g_gil_waiters;
static _Atomic int g_gil_sources;
#define GIL_WAIT_CAP 512
static pthread_mutex_t g_gil_wait_mu = PTHREAD_MUTEX_INITIALIZER;
static int64_t g_gil_waits[GIL_WAIT_CAP];
static int g_gil_wait_n;
static _Atomic int g_gil_wait_arm;
#define GIL_PREEMPT_SIG SIGRTMIN
static pthread_key_t g_detach_key;
static pthread_once_t g_detach_once = PTHREAD_ONCE_INIT;
static jobject g_loader;
static _Thread_local jni_thread_t jni_tls;

/* One TLS lookup for the rest of this call. */
static jni_thread_t *jni_this(void) { return &jni_tls; }

static void detach_foreign(void *ignored) {
  (void)ignored;
  jni_tls.env = NULL;
  if (g_vm != NULL) {
    (*g_vm)->DetachCurrentThread(g_vm);
  }
}

static void init_detach_key(void) {
  pthread_key_create(&g_detach_key, detach_foreign);
}

static void ensure_detach_key(void) {
  pthread_once(&g_detach_once, init_detach_key);
}

static int64_t gil_now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static void gil_note(int64_t waited) {
  if (!atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) ||
      waited < 0) {
    return;
  }
  pthread_mutex_lock(&g_gil_wait_mu);
  if (g_gil_wait_n < GIL_WAIT_CAP) {
    g_gil_waits[g_gil_wait_n] = waited;
    g_gil_wait_n += 1;
  }
  pthread_mutex_unlock(&g_gil_wait_mu);
}

static void gil_install_preempt(void) {}

static pthread_once_t g_rt_guard_once = PTHREAD_ONCE_INIT;
static int32_t g_rt_guard_abort = 0;

static void jni_rt_guard_init(void) {
  const char *v = getenv("JNI_ABORT_ON_RT_GIL");
  if (v != NULL && v[0] != '\0') {
    g_rt_guard_abort = !(v[0] == '0' && v[1] == '\0') ? 1 : 0;
    return;
  }
  {
    char prop[PROP_VALUE_MAX];
    if (__system_property_get("debug.jni.abort_on_rt_gil", prop) > 0) {
      g_rt_guard_abort = !(prop[0] == '0' && prop[1] == '\0') ? 1 : 0;
      return;
    }
  }
  g_rt_guard_abort = 0;
}

static inline int jni_rt_guard_should_abort(void) {
  pthread_once(&g_rt_guard_once, jni_rt_guard_init);
  return g_rt_guard_abort != 0;
}

MOONBIT_FFI_EXPORT
int32_t jni_is_realtime_thread(void) {
  int policy = 0;
  struct sched_param param;
  if (pthread_getschedparam(pthread_self(), &policy, &param) == 0) {
    if (policy == SCHED_FIFO || policy == SCHED_RR) {
      return 1;
    }
    return 0;
  }
  policy = sched_getscheduler(0);
  if (policy == SCHED_FIFO || policy == SCHED_RR) {
    return 1;
  }
  return 0;
}

static inline void jni_rt_guard_check(void) {
  if (__builtin_expect(jni_rt_guard_should_abort(), 0) &&
      jni_is_realtime_thread()) {
    fprintf(stderr,
            "jni: fatal: attempted to acquire MoonBit GIL on a real-time "
            "(SCHED_FIFO/SCHED_RR) thread (JNI_ABORT_ON_RT_GIL is set)\n");
    __android_log_print(
        ANDROID_LOG_FATAL, "mbt-jni",
        "attempted to acquire MoonBit GIL on a real-time "
        "(SCHED_FIFO/SCHED_RR) thread (JNI_ABORT_ON_RT_GIL is set)");
    abort();
  }
}

static void gil_lock(void) {
  jni_rt_guard_check();
  if (__builtin_expect(
          atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) != 0, 0)) {
    int64_t t0 = gil_now();
    atomic_fetch_add_explicit(&g_gil_waiters, 1, memory_order_relaxed);
    pthread_mutex_lock(&g_gil);
    atomic_fetch_sub_explicit(&g_gil_waiters, 1, memory_order_relaxed);
    jni_tls.gil_held = 1;
    gil_note(gil_now() - t0);
    return;
  }
  if (__builtin_expect(pthread_mutex_trylock(&g_gil) != 0, 0)) {
    atomic_fetch_add_explicit(&g_gil_waiters, 1, memory_order_relaxed);
    pthread_mutex_lock(&g_gil);
    atomic_fetch_sub_explicit(&g_gil_waiters, 1, memory_order_relaxed);
  }
  jni_tls.gil_held = 1;
}

static void gil_unlock(void) {
  jni_tls.gil_held = 0;
  pthread_mutex_unlock(&g_gil);
}

/* Called from FFI that a long compute actually reaches. A pure unboxed loop
 * never returns to C, and this toolchain inserts no safepoint, so a signal
 * steal was tried and rejected: it aborted the process. Yielding here is the
 * handoff a callback can rely on. */
void jni_gil_safepoint(void) {
  if (!jni_tls.gil_held) {
    return;
  }
  if (atomic_load_explicit(&g_gil_waiters, memory_order_relaxed) == 0) {
    return;
  }
  gil_unlock();
  sched_yield();
  gil_lock();
}

static inline int gil_needed(void) {
  return atomic_load_explicit(&g_gil_sources, memory_order_acquire) > 0 ||
         atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) != 0;
}

static inline void gil_maybe_drop_t(jni_thread_t *t) {
  if (t->gil_held && !gil_needed() &&
      atomic_load_explicit(&g_gil_waiters, memory_order_relaxed) == 0) {
    t->gil_held = 0;
    pthread_mutex_unlock(&g_gil);
  }
}

void jni_gil_source_inc(void) {
  jni_thread_t *t = jni_this();
  atomic_fetch_add_explicit(&g_gil_sources, 1, memory_order_acq_rel);
  if (t->moonbit_depth > 0 && !t->gil_held) {
    gil_lock();
  }
}

void jni_gil_source_dec(void) {
  atomic_fetch_sub_explicit(&g_gil_sources, 1, memory_order_acq_rel);
}

/* Live GIL sources (AnyThread callbacks). 0 = lock-free single-thread path. */
MOONBIT_FFI_EXPORT
int64_t jni_gil_source_count(void) {
  return (int64_t)atomic_load_explicit(&g_gil_sources, memory_order_acquire);
}

void jni_gil_enter(void) {
  jni_tls.moonbit_depth += 1;
  if (jni_tls.gil_held) {
    return;
  }
  jni_rt_guard_check();
  if (gil_needed()) {
    gil_lock();
  }
}

void jni_gil_exit(void) {
  if (jni_tls.moonbit_depth > 0) {
    jni_tls.moonbit_depth -= 1;
  }
  if (jni_tls.moonbit_depth == 0 && jni_tls.gil_held) {
    gil_unlock();
  }
}

int32_t jni_gil_release(void) {
  if (!jni_tls.gil_held) {
    return 0;
  }
  gil_unlock();
  return 1;
}

int32_t jni_gil_leaf_release(void) {
  if (!jni_tls.gil_held) {
    return 0;
  }
  if (atomic_load_explicit(&g_gil_waiters, memory_order_relaxed) == 0 &&
      atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) == 0) {
    return 0;
  }
  gil_unlock();
  return 1;
}

void jni_gil_restore(int32_t token) {
  if (!token || jni_tls.gil_held) {
    return;
  }
  /* Always acquire the mutex before checking gil_maybe_drop_t so a foreign
   * thread dropping g_gil_sources to 0 cannot race with this restore. */
  gil_lock();
  gil_maybe_drop_t(jni_this());
}

void jni_gil_restore_ptr(int32_t *token) { jni_gil_restore(*token); }

int32_t jni_gil_hold(void) {
  jni_tls.moonbit_depth += 1;
  if (jni_tls.gil_held) {
    return 0;
  }
  jni_rt_guard_check();
  if (!gil_needed()) {
    return 0;
  }
  gil_lock();
  return 1;
}

void jni_gil_unhold(int32_t acquired) {
  (void)acquired;
  if (jni_tls.moonbit_depth > 0) {
    jni_tls.moonbit_depth -= 1;
  }
  if (jni_tls.moonbit_depth == 0 && jni_tls.gil_held) {
    gil_unlock();
  }
}

void jni_gil_ping(void) {
  int32_t token = jni_gil_release();
  gil_lock();
  if (!token) {
    gil_unlock();
  }
}

int32_t jni_gil_touch(int32_t x) {
  jni_gil_safepoint();
  return x + 1;
}

void jni_gil_wait_reset(void) {
  pthread_mutex_lock(&g_gil_wait_mu);
  g_gil_wait_n = 0;
  pthread_mutex_unlock(&g_gil_wait_mu);
}

void jni_gil_wait_arm(int32_t on) {
  int val = on ? 1 : 0;
  atomic_store_explicit(&g_gil_wait_arm, val, memory_order_release);
  if (val && jni_tls.moonbit_depth > 0 && !jni_tls.gil_held) {
    gil_lock();
  }
}

int32_t jni_gil_wait_count(void) {
  int32_t n;
  pthread_mutex_lock(&g_gil_wait_mu);
  n = g_gil_wait_n;
  pthread_mutex_unlock(&g_gil_wait_mu);
  return n;
}

static int gil_wait_cmp(const void *a, const void *b) {
  int64_t x = *(const int64_t *)a;
  int64_t y = *(const int64_t *)b;
  return (x > y) - (x < y);
}

int64_t jni_gil_wait_pct(int32_t pct) {
  int n;
  int index;
  int64_t result;
  pthread_mutex_lock(&g_gil_wait_mu);
  n = g_gil_wait_n;
  if (n > GIL_WAIT_CAP) {
    n = GIL_WAIT_CAP;
  }
  if (n <= 0) {
    pthread_mutex_unlock(&g_gil_wait_mu);
    return -1;
  }
  if (n > 1) {
    qsort(g_gil_waits, (size_t)n, sizeof(int64_t), gil_wait_cmp);
  }
  if (pct < 0) {
    pct = 0;
  }
  if (pct > 100) {
    pct = 100;
  }
  index = (pct * (n - 1)) / 100;
  result = g_gil_waits[index];
  pthread_mutex_unlock(&g_gil_wait_mu);
  return result;
}

void jni_gil_unhold_ptr(int32_t *acquired) { jni_gil_unhold(*acquired); }

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
  (void)reserved;
  g_vm = vm;
  ensure_detach_key();
  gil_install_preempt();
  jni_register_natives(vm);
  return JNI_VERSION_1_6;
}

void jni_bind_vm(JNIEnv *env) { (*env)->GetJavaVM(env, &g_vm); }

static JNIEnv *ensure_env(jni_thread_t *t) {
  JNIEnv *env = NULL;
  jint st;
  if (t->env != NULL) {
    return t->env;
  }
  if (g_vm == NULL) {
    return NULL;
  }
  st = (*g_vm)->GetEnv(g_vm, (void **)&env, JNI_VERSION_1_6);
  if (st == JNI_OK) {
    t->env = env;
    return env;
  }
  if (st == JNI_EDETACHED) {
    ensure_detach_key();
    if ((*g_vm)->AttachCurrentThread(g_vm, &env, NULL) != JNI_OK) {
      return NULL;
    }
    t->env = env;
    pthread_setspecific(g_detach_key, (void *)1);
    return env;
  }
  return NULL;
}

/* Non-attaching env lookup for GC finalizers: NEVER calls AttachCurrentThread(). */
JNIEnv *jni_try_env_attached(void) {
  jni_thread_t *t = jni_this();
  JNIEnv *env = NULL;
  if (t->env != NULL) {
    return t->env;
  }
  if (g_vm == NULL) {
    return NULL;
  }
  if ((*g_vm)->GetEnv(g_vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) {
    t->env = env;
    return env;
  }
  return NULL;
}

typedef struct {
  jobject ref;
  int is_weak;
} jni_deferred_ref_t;

static pthread_mutex_t g_defer_ref_mu = PTHREAD_MUTEX_INITIALIZER;
static jni_deferred_ref_t *g_defer_refs = NULL;
static size_t g_defer_refs_len = 0;
static size_t g_defer_refs_cap = 0;
static _Atomic size_t g_defer_refs_pending = 0;

void jni_defer_delete_ref(jobject ref, int is_weak) {
  if (ref == NULL) {
    return;
  }
  pthread_mutex_lock(&g_defer_ref_mu);
  if (g_defer_refs_len == g_defer_refs_cap) {
    size_t next_cap = g_defer_refs_cap == 0 ? 64 : g_defer_refs_cap * 2;
    jni_deferred_ref_t *grown = (jni_deferred_ref_t *)realloc(
        g_defer_refs, next_cap * sizeof(jni_deferred_ref_t));
    if (grown != NULL) {
      g_defer_refs = grown;
      g_defer_refs_cap = next_cap;
    }
  }
  if (g_defer_refs_len < g_defer_refs_cap) {
    g_defer_refs[g_defer_refs_len].ref = ref;
    g_defer_refs[g_defer_refs_len].is_weak = is_weak;
    g_defer_refs_len += 1;
    atomic_store_explicit(&g_defer_refs_pending, g_defer_refs_len,
                          memory_order_release);
  }
  pthread_mutex_unlock(&g_defer_ref_mu);
}

void jni_drain_deferred_refs(JNIEnv *env) {
  jni_deferred_ref_t *batch = NULL;
  size_t count = 0;
  size_t i;
  if (env == NULL) {
    return;
  }
  if (atomic_load_explicit(&g_defer_refs_pending, memory_order_acquire) == 0) {
    return;
  }
  pthread_mutex_lock(&g_defer_ref_mu);
  if (g_defer_refs_len > 0) {
    batch = g_defer_refs;
    count = g_defer_refs_len;
    g_defer_refs = NULL;
    g_defer_refs_len = 0;
    g_defer_refs_cap = 0;
    atomic_store_explicit(&g_defer_refs_pending, 0, memory_order_release);
  }
  pthread_mutex_unlock(&g_defer_ref_mu);
  for (i = 0; i < count; i++) {
    if (batch[i].is_weak) {
      (*env)->DeleteWeakGlobalRef(env, (jweak)batch[i].ref);
    } else {
      (*env)->DeleteGlobalRef(env, batch[i].ref);
    }
  }
  free(batch);
}

static JNIEnv *env_require(void) {
  JNIEnv *env = ensure_env(jni_this());
  if (env == NULL) {
    fprintf(stderr, "jni: env is not bound\n");
    abort();
  }
  jni_drain_deferred_refs(env);
  return env;
}

static void promote_call_pending(jni_thread_t *t, JNIEnv *env) {
  if (t->call_pending == NULL) {
    return;
  }
  if (t->pending == NULL) {
    t->pending = t->call_pending;
  } else if (env != NULL) {
    (*env)->DeleteGlobalRef(env, t->call_pending);
  }
  t->call_pending = NULL;
}

static int java_enter(jni_thread_t *t, JNIEnv **out) {
  JNIEnv *env = ensure_env(t);
  if (env == NULL) {
    fprintf(stderr, "jni: env is not bound\n");
    abort();
  }
  jni_drain_deferred_refs(env);
  promote_call_pending(t, env);
  t->failed = 0;
  if (t->is_short) {
    return 0;
  }
  t->lookup_miss = 0;
  *out = env;
  return 1;
}

void jni_env_enter(JNIEnv *env) {
  jni_tls.env = env;
  jni_bind_vm(env);
}

void jni_env_leave(void) { jni_tls.env = NULL; }

void jni_leave_native(void) {
  jni_thread_t *t = jni_this();
  JNIEnv *env = t->env;
  /* DeleteGlobalRef is explicitly safe even while a Java exception is pending. */
  if (env != NULL) {
    if (t->call_pending != NULL) {
      (*env)->DeleteGlobalRef(env, t->call_pending);
    }
    if (t->pending != NULL) {
      (*env)->DeleteGlobalRef(env, t->pending);
    }
    jni_drain_deferred_refs(env);
  }
  t->call_pending = NULL;
  t->pending = NULL;
  t->failed = 0;
  t->is_short = 0;
  t->lookup_miss = 0;
  t->env = NULL;
}

void jni_entry_exit(JNIEnv *env) {
  if (env != NULL) {
    jni_drain_deferred_refs(env);
  }
  promote_call_pending(jni_this(), env);
  if (jni_tls.pending != NULL && env != NULL) {
    jthrowable local = (*env)->NewLocalRef(env, jni_tls.pending);
    (*env)->DeleteGlobalRef(env, jni_tls.pending);
    jni_tls.pending = NULL;
    if (local != NULL) {
      (*env)->Throw(env, local);
    }
  }
  jni_tls.failed = 0;
  jni_tls.is_short = 0;
  jni_tls.lookup_miss = 0;
  jni_tls.env = NULL;
}

void *jni_env_current(void) { return (void *)env_require(); }

void *jni_current_env(void) { return ensure_env(jni_this()); }

void *jni_ensure_env(void) { return (void *)ensure_env(jni_this()); }

int32_t jni_in_native(void) { return jni_tls.env != NULL ? 1 : 0; }

static int stash(jni_thread_t *t, JNIEnv *env);

void jni_capture_exception(void *env) { stash(jni_this(), (JNIEnv *)env); }

void *jni_app_loader(void) {
  return (void *)__atomic_load_n(&g_loader, __ATOMIC_ACQUIRE);
}

int32_t jni_env_is_bound(void) { return ensure_env(jni_this()) != NULL ? 1 : 0; }

static jobject unwrap(void *p) {
  if (p == NULL) {
    return NULL;
  }
  return ((jni_object_t *)p)->obj;
}

static int32_t g_live_globals;

static void live_add(void) {
  __atomic_fetch_add(&g_live_globals, 1, __ATOMIC_RELAXED);
}

static void live_sub(void) {
  __atomic_fetch_sub(&g_live_globals, 1, __ATOMIC_RELAXED);
}

int32_t jni_live_globals(void) {
  return __atomic_load_n(&g_live_globals, __ATOMIC_RELAXED);
}

static void jni_object_finalize(void *p) {
  jni_object_t *o = (jni_object_t *)p;
  JNIEnv *env;
  jobject ref = o->obj;
  if (ref == NULL) {
    return;
  }
  o->obj = NULL;
  live_sub();
  /* Never release the MoonBit GIL or AttachCurrentThread() inside a finalizer:
   * delete directly when this thread is already attached, otherwise defer. */
  env = jni_try_env_attached();
  if (env != NULL) {
    (*env)->DeleteGlobalRef(env, ref);
  } else {
    jni_defer_delete_ref(ref, 0);
  }
}

/* `local` is consumed (DeleteLocalRef) on every path that returns. */
static void *wrap_local(JNIEnv *env, jobject local) {
  jobject global;
  jni_object_t *o;
  if (local == NULL) {
    return NULL;
  }
  jni_drain_deferred_refs(env);
  global = (*env)->NewGlobalRef(env, local);
  (*env)->DeleteLocalRef(env, local);
  if (global == NULL) {
    return NULL;
  }
  o = (jni_object_t *)moonbit_make_external_object(jni_object_finalize,
                                                   sizeof(jobject));
  o->obj = global;
  live_add();
  return o;
}

static void *wrap_existing_global(jobject global) {
  jni_object_t *o;
  if (global == NULL) {
    return NULL;
  }
  o = (jni_object_t *)moonbit_make_external_object(jni_object_finalize,
                                                   sizeof(jobject));
  o->obj = global;
  live_add();
  return o;
}

void *jni_promote(JNIEnv *env, jobject local) {
  if (local == NULL) {
    return NULL;
  }
  return wrap_local(env, local);
}

/* Stash a pending exception as a global ref. Returns 1 if one was pending. */
static int32_t gil_release_t(jni_thread_t *t) {
  if (!t->gil_held) {
    return 0;
  }
  t->gil_held = 0;
  pthread_mutex_unlock(&g_gil);
  return 1;
}

static int32_t gil_leaf_release_t(jni_thread_t *t) {
  if (!t->gil_held) {
    return 0;
  }
  if (atomic_load_explicit(&g_gil_waiters, memory_order_relaxed) == 0 &&
      atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) == 0) {
    return 0;
  }
  t->gil_held = 0;
  pthread_mutex_unlock(&g_gil);
  return 1;
}

static void gil_restore_t(jni_thread_t *t, int32_t token) {
  if (!token || t->gil_held) {
    return;
  }
  if (__builtin_expect(
          atomic_load_explicit(&g_gil_wait_arm, memory_order_relaxed) != 0, 0)) {
    int64_t t0 = gil_now();
    atomic_fetch_add_explicit(&g_gil_waiters, 1, memory_order_relaxed);
    pthread_mutex_lock(&g_gil);
    atomic_fetch_sub_explicit(&g_gil_waiters, 1, memory_order_relaxed);
    t->gil_held = 1;
    gil_note(gil_now() - t0);
    return;
  }
  pthread_mutex_lock(&g_gil);
  t->gil_held = 1;
  gil_maybe_drop_t(t);
}

typedef struct {
  jni_thread_t *thr;
  int32_t token;
} jni_gil_frame;

static void jni_gil_frame_end(jni_gil_frame *frame) {
  gil_restore_t(frame->thr, frame->token);
}

#undef JNI_GIL_RELEASE_SCOPE
#define JNI_GIL_RELEASE_SCOPE                                                  \
  jni_gil_frame jni_gil_frame_ __attribute__((cleanup(jni_gil_frame_end))) = { \
      t, gil_release_t(t)}
#undef JNI_GIL_LEAF_SCOPE
#define JNI_GIL_LEAF_SCOPE                                                     \
  jni_gil_frame jni_gil_frame_ __attribute__((cleanup(jni_gil_frame_end))) = { \
      t, gil_leaf_release_t(t)}

static int stash(jni_thread_t *t, JNIEnv *env) {
  jthrowable ex;
  if (!(*env)->ExceptionCheck(env)) {
    return 0;
  }
  ex = (*env)->ExceptionOccurred(env);
  (*env)->ExceptionClear(env);
  if (t->call_pending != NULL) {
    (*env)->DeleteGlobalRef(env, t->call_pending);
    t->call_pending = NULL;
  }
  if (ex != NULL) {
    t->call_pending = (*env)->NewGlobalRef(env, ex);
    (*env)->DeleteLocalRef(env, ex);
  }
  t->failed = 1;
  t->is_short = 1;
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t jni_failed(void) { return jni_tls.failed ? 1 : 0; }

MOONBIT_FFI_EXPORT
void *jni_take_exception(void) {
  jobject pending = jni_tls.call_pending;
  jni_tls.call_pending = NULL;
  jni_tls.failed = 0;
  jni_tls.is_short = 0;
  jni_tls.lookup_miss = 0;
  return wrap_existing_global(pending);
}

MOONBIT_FFI_EXPORT
int32_t jni_test_nested_gil(void) {
  int before;
  int32_t token;
  int ok;
  jni_gil_source_inc();
  before = jni_tls.gil_held;
  token = jni_gil_hold();
  jni_gil_unhold(token);
  ok = (before && jni_tls.gil_held) ? 1 : 0;
  jni_gil_source_dec();
  return ok;
}

/* `ClassLoader.loadClass(String)`; resolved once against
 * `java/lang/ClassLoader`, so it dispatches to whatever loader `g_loader` is. */
static jmethodID g_load_class_mid;

static jclass load_with_loader(JNIEnv *env, const char *slash) {
  jni_thread_t *t = jni_this();
  char dotted[512];
  size_t n;
  size_t i;
  jstring jname;
  jclass cls;
  jobject loader = __atomic_load_n(&g_loader, __ATOMIC_ACQUIRE);
  if (loader == NULL || slash == NULL) {
    return NULL;
  }
  n = strlen(slash);
  if (n == 0 || n >= sizeof(dotted)) {
    return NULL;
  }
  for (i = 0; i < n; i++) {
    dotted[i] = slash[i] == '/' ? '.' : slash[i];
  }
  dotted[n] = '\0';
  {
    JNI_GIL_RELEASE_SCOPE;
    jmethodID mid = __atomic_load_n(&g_load_class_mid, __ATOMIC_ACQUIRE);
    if (mid == NULL) {
      jclass loader_cls = (*env)->FindClass(env, "java/lang/ClassLoader");
      if (loader_cls != NULL) {
        mid = (*env)->GetMethodID(env, loader_cls, "loadClass",
                                  "(Ljava/lang/String;)Ljava/lang/Class;");
        (*env)->DeleteLocalRef(env, loader_cls);
      }
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        mid = NULL;
      }
      if (mid == NULL) {
        return NULL;
      }
      __atomic_store_n(&g_load_class_mid, mid, __ATOMIC_RELEASE);
    }
    jname = (*env)->NewStringUTF(env, dotted);
    cls = NULL;
    if (jname != NULL && !(*env)->ExceptionCheck(env)) {
      jni_count_tick();
      cls = (jclass)(*env)->CallObjectMethod(env, loader, mid, jname);
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      if (cls != NULL) {
        (*env)->DeleteLocalRef(env, cls);
        cls = NULL;
      }
    }
    if (jname != NULL) {
      (*env)->DeleteLocalRef(env, jname);
    }
  }
  return cls;
}

static jclass find_class_plain(JNIEnv *env, const char *slash) {
  jclass cls = (*env)->FindClass(env, slash);
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
    if (cls != NULL) {
      (*env)->DeleteLocalRef(env, cls);
    }
    return NULL;
  }
  return cls;
}

/* The class lookup every C file uses (declared in runtime.h). Both orders
 * end with the other source, clear the pending exception of a failed
 * lookup, and return a local ref or NULL.
 *
 * jni_find_class_any: `FindClass` first. Framework/boot classes resolve
 * without a Java call; app classes fall back to the app `ClassLoader`
 * captured by `jni_bind_app`. Used for SDK classes (MemberCell, fields). */
jclass jni_find_class_any(JNIEnv *env, const char *slash) {
  jclass cls;
  if (env == NULL || slash == NULL) {
    return NULL;
  }
  cls = find_class_plain(env, slash);
  if (cls != NULL) {
    return cls;
  }
  return load_with_loader(env, slash);
}

/* jni_find_app_class: app `ClassLoader` first. For classes shipped in the
 * app dex (`mbt/runtime/MbtHandler`, test probes). On a thread attached by
 * native code, `FindClass` would consult the system loader, which in some
 * hosts (test runners) resolves a different copy of the class. */
jclass jni_find_app_class(JNIEnv *env, const char *slash) {
  jclass cls;
  if (env == NULL || slash == NULL) {
    return NULL;
  }
  cls = load_with_loader(env, slash);
  if (cls != NULL) {
    return cls;
  }
  return find_class_plain(env, slash);
}

extern void jni_capture_main_looper(void);

static void publish_app_loader(JNIEnv *env, jobject local_loader) {
  jobject expected = NULL;
  jobject global;
  if (local_loader == NULL) {
    return;
  }
  global = (*env)->NewGlobalRef(env, local_loader);
  if (global == NULL) {
    return;
  }
  if (!__atomic_compare_exchange_n(&g_loader, &expected, global, 0,
                                   __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
    (*env)->DeleteGlobalRef(env, global);
  }
}

void jni_bind_app(JNIEnv *env, jobject context) {
  jni_thread_t *t = jni_this();
  jclass cls;
  jmethodID mid;
  jobject loader;
  jni_capture_main_looper();
  if (context == NULL || __atomic_load_n(&g_loader, __ATOMIC_ACQUIRE) != NULL) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    cls = (*env)->GetObjectClass(env, context);
    mid = cls != NULL ? (*env)->GetMethodID(env, cls, "getClassLoader",
                                            "()Ljava/lang/ClassLoader;")
                      : NULL;
    jni_count_tick();
    loader = (cls != NULL && mid != NULL)
                 ? (*env)->CallObjectMethod(env, context, mid)
                 : NULL;
    if ((*env)->ExceptionCheck(env) || loader == NULL) {
      (*env)->ExceptionClear(env);
      if (loader != NULL) {
        (*env)->DeleteLocalRef(env, loader);
      }
      if (cls != NULL) {
        (*env)->DeleteLocalRef(env, cls);
      }
      fprintf(stderr, "jni: getClassLoader failed\n");
      abort();
    }
    publish_app_loader(env, loader);
    (*env)->DeleteLocalRef(env, loader);
    (*env)->DeleteLocalRef(env, cls);
  }
}

void jni_bind_loader_from_object(JNIEnv *env, jobject owner) {
  jni_thread_t *t = jni_this();
  jclass ctx_cls = NULL;
  jclass cls = NULL;
  jclass class_cls = NULL;
  jmethodID mid = NULL;
  jobject loader = NULL;
  jni_capture_main_looper();
  if (env == NULL || owner == NULL ||
      __atomic_load_n(&g_loader, __ATOMIC_ACQUIRE) != NULL) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    ctx_cls = (*env)->FindClass(env, "android/content/Context");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      ctx_cls = NULL;
    }
    if (ctx_cls != NULL && (*env)->IsInstanceOf(env, owner, ctx_cls)) {
      mid = (*env)->GetMethodID(env, ctx_cls, "getClassLoader",
                                "()Ljava/lang/ClassLoader;");
      if (mid != NULL) {
        loader = (*env)->CallObjectMethod(env, owner, mid);
      }
    }
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      if (loader != NULL) {
        (*env)->DeleteLocalRef(env, loader);
      }
      loader = NULL;
    }
    if (loader == NULL) {
      cls = (*env)->GetObjectClass(env, owner);
      class_cls = (*env)->FindClass(env, "java/lang/Class");
      if (cls != NULL && class_cls != NULL) {
        mid = (*env)->GetMethodID(env, class_cls, "getClassLoader",
                                  "()Ljava/lang/ClassLoader;");
        if (mid != NULL) {
          loader = (*env)->CallObjectMethod(env, cls, mid);
        }
      }
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        if (loader != NULL) {
          (*env)->DeleteLocalRef(env, loader);
        }
        loader = NULL;
      }
    }
    if (loader != NULL) {
      publish_app_loader(env, loader);
      (*env)->DeleteLocalRef(env, loader);
    }
    if (class_cls != NULL) {
      (*env)->DeleteLocalRef(env, class_cls);
    }
    if (cls != NULL) {
      (*env)->DeleteLocalRef(env, cls);
    }
    if (ctx_cls != NULL) {
      (*env)->DeleteLocalRef(env, ctx_cls);
    }
  }
}

void jni_stash_throwable_local(JNIEnv *env, jthrowable local_ex) {
  jni_thread_t *t = jni_this();
  if (env == NULL || local_ex == NULL) {
    return;
  }
  if (t->call_pending != NULL) {
    (*env)->DeleteGlobalRef(env, t->call_pending);
    t->call_pending = NULL;
  }
  t->call_pending = (*env)->NewGlobalRef(env, local_ex);
  t->failed = 1;
}

typedef struct {
  int left;
  int fd;
  int first;
} jni_unwind_state_t;

static const char *jni_path_basename(const char *path) {
  const char *slash;
  if (path == NULL || path[0] == '\0') {
    return "?";
  }
  slash = strrchr(path, '/');
  return slash != NULL ? slash + 1 : path;
}

static _Unwind_Reason_Code jni_unwind_frame(struct _Unwind_Context *ctx, void *arg) {
  uintptr_t pc;
  uintptr_t rel;
  Dl_info info;
  const char *lib = "?";
  const char *sym = NULL;
  jni_unwind_state_t *st = (jni_unwind_state_t *)arg;
  if (st->left <= 0) {
    return _URC_END_OF_STACK;
  }
  st->left -= 1;
  pc = _Unwind_GetIP(ctx);
  if (pc == 0) {
    return _URC_END_OF_STACK;
  }
  rel = pc;
  if (dladdr((void *)(pc - 1), &info)) {
    if (info.dli_fname != NULL) {
      lib = jni_path_basename(info.dli_fname);
    }
    if (info.dli_fbase != NULL && (pc - 1) >= (uintptr_t)info.dli_fbase) {
      rel = (pc - 1) - (uintptr_t)info.dli_fbase;
    }
    sym = info.dli_sname;
  }
  __android_log_print(ANDROID_LOG_ERROR, "jni-mbt", "moonbit at %s+0x%lx (%s)",
                      lib, (unsigned long)rel, sym != NULL ? sym : "?");
  if (st->fd >= 0) {
    char entry[256];
    int n;
    if (!st->first) {
      jni_write_all_fd(st->fd, ",", 1);
    }
    st->first = 0;
    jni_write_all_fd(st->fd, "{\"lib\":\"", 8);
    jni_write_json_escaped_fd(st->fd, lib);
    n = snprintf(entry, sizeof(entry), "\",\"offset\":\"0x%lx\"",
                 (unsigned long)rel);
    if (n > 0) {
      if ((size_t)n >= sizeof(entry)) {
        n = (int)sizeof(entry) - 1;
      }
      jni_write_all_fd(st->fd, entry, (size_t)n);
    }
    if (sym != NULL) {
      jni_write_all_fd(st->fd, ",\"symbol\":\"", 11);
      jni_write_json_escaped_fd(st->fd, sym);
      jni_write_all_fd(st->fd, "\"", 1);
    }
    jni_write_all_fd(st->fd, "}", 1);
  }
  return _URC_NO_REASON;
}

static void jni_log_java_stack(void) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass thread_cls;
  jclass element_cls;
  jmethodID current;
  jmethodID traces;
  jmethodID text;
  jobject thread;
  jobjectArray frames;
  jsize n;
  jsize i;
  if (env == NULL) {
    __android_log_print(ANDROID_LOG_ERROR, "jni-mbt", "java stack: no env");
    return;
  }
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionDescribe(env);
    (*env)->ExceptionClear(env);
  }
  thread_cls = (*env)->FindClass(env, "java/lang/Thread");
  if (thread_cls == NULL) {
    (*env)->ExceptionClear(env);
    return;
  }
  current = (*env)->GetStaticMethodID(env, thread_cls, "currentThread",
                                       "()Ljava/lang/Thread;");
  traces = (*env)->GetMethodID(env, thread_cls, "getStackTrace",
                                "()[Ljava/lang/StackTraceElement;");
  thread = (*env)->CallStaticObjectMethod(env, thread_cls, current);
  frames = (jobjectArray)(*env)->CallObjectMethod(env, thread, traces);
  if (frames == NULL) {
    (*env)->ExceptionClear(env);
    return;
  }
  element_cls = (*env)->FindClass(env, "java/lang/Object");
  text = (*env)->GetMethodID(env, element_cls, "toString", "()Ljava/lang/String;");
  n = (*env)->GetArrayLength(env, frames);
  if (n > 16) {
    n = 16;
  }
  for (i = 0; i < n; i++) {
    jobject frame = (*env)->GetObjectArrayElement(env, frames, i);
    jstring line = (jstring)(*env)->CallObjectMethod(env, frame, text);
    const char *utf = line == NULL ? NULL : (*env)->GetStringUTFChars(env, line, NULL);
    __android_log_print(ANDROID_LOG_ERROR, "jni-mbt", "java at %s",
                        utf == NULL ? "?" : utf);
    if (utf != NULL) {
      (*env)->ReleaseStringUTFChars(env, line, utf);
    }
    if (line != NULL) {
      (*env)->DeleteLocalRef(env, line);
    }
    (*env)->DeleteLocalRef(env, frame);
  }
  (*env)->ExceptionClear(env);
}

static void jni_log_abort(const char *why) {
  jni_unwind_state_t st;
  st.left = 24;
  st.fd = -1;
  st.first = 1;
  __android_log_print(ANDROID_LOG_ERROR, "jni-mbt", "abort: %s", why);
  if (g_crash_log_path[0] != '\0') {
    st.fd = open(g_crash_log_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (st.fd >= 0) {
      jni_write_all_fd(st.fd, "{\"kind\":\"native_panic\",\"reason\":\"", 33);
      jni_write_json_escaped_fd(st.fd, why);
      jni_write_all_fd(st.fd, "\",\"frames\":[", 12);
    }
  }
  _Unwind_Backtrace(jni_unwind_frame, &st);
  if (st.fd >= 0) {
    jni_write_all_fd(st.fd, "]}\n", 3);
    close(st.fd);
  }
  jni_log_java_stack();
}

void __wrap_moonbit_panic(void) {
  jni_log_abort("moonbit panic");
  abort();
}

MOONBIT_FFI_EXPORT
void jni_abort_member(moonbit_bytes_t kind, moonbit_bytes_t owner,
                      moonbit_bytes_t name, moonbit_bytes_t sig) {
  char buf[256];
  char k_s[64], o_s[128], n_s[128], s_s[128];
  char *k_h = NULL, *o_h = NULL, *n_h = NULL, *s_h = NULL;
  const char *k_p = NULL, *o_p = NULL, *n_p = NULL, *s_p = NULL;
  (void)jni_bytes_to_cstr(kind, k_s, sizeof(k_s), &k_h, &k_p);
  (void)jni_bytes_to_cstr(owner, o_s, sizeof(o_s), &o_h, &o_p);
  (void)jni_bytes_to_cstr(name, n_s, sizeof(n_s), &n_h, &n_p);
  (void)jni_bytes_to_cstr(sig, s_s, sizeof(s_s), &s_h, &s_p);
  snprintf(buf, sizeof(buf), "%s not found: %s %s %s",
           k_p != NULL ? k_p : "<invalid>", o_p != NULL ? o_p : "<invalid>",
           n_p != NULL ? n_p : "<invalid>", s_p != NULL ? s_p : "<invalid>");
  jni_cstr_free(k_h);
  jni_cstr_free(o_h);
  jni_cstr_free(n_h);
  jni_cstr_free(s_h);
  jni_log_abort(buf);
  abort();
}

MOONBIT_FFI_EXPORT
void jni_abort_null(void) {
  jni_log_abort("null where the binding promised a value");
  abort();
}

MOONBIT_FFI_EXPORT
int32_t jni_lookup_miss(void) { return jni_tls.lookup_miss ? 1 : 0; }

MOONBIT_FFI_EXPORT
int32_t jni_is_short(void) { return jni_tls.is_short ? 1 : 0; }

MOONBIT_FFI_EXPORT
int32_t jni_is_null(void *p) { return p == NULL ? 1 : 0; }

MOONBIT_FFI_EXPORT
void *jni_assume_object(void *p) { return p; }

MOONBIT_FFI_EXPORT
void *jni_find_class(void *env_ptr, moonbit_bytes_t name) {
  JNIEnv *env;
  jclass cls;
  char name_s[256];
  char *name_h = NULL;
  const char *name_p = NULL;
  jni_thread_t *t = jni_this();
  (void)env_ptr;
  if (!java_enter(t, &env)) {
    return NULL;
  }
  if (!jni_bytes_to_cstr(name, name_s, sizeof(name_s), &name_h, &name_p)) {
    jni_tls.lookup_miss = 1;
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    cls = jni_find_class_any(env, name_p);
  }
  if (cls == NULL) {
    fprintf(stderr, "jni: class not found: %s\n", name_p);
    jni_cstr_free(name_h);
    abort();
  }
  jni_cstr_free(name_h);
  return wrap_local(env, cls);
}

MOONBIT_FFI_EXPORT
void *jni_get_object_class(void *env_ptr, void *obj) {
  JNIEnv *env;
  jclass cls;
  jni_thread_t *t = jni_this();
  (void)env_ptr;
  if (!java_enter(t, &env)) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    cls = (*env)->GetObjectClass(env, unwrap(obj));
    if (stash(t, env) || cls == NULL) {
      if (cls != NULL) {
        (*env)->DeleteLocalRef(env, cls);
      }
      return NULL;
    }
  }
  return wrap_local(env, cls);
}

MOONBIT_FFI_EXPORT
void *jni_get_method(void *env_ptr, void *cls, moonbit_bytes_t name,
                     moonbit_bytes_t sig) {
  JNIEnv *env;
  jmethodID mid;
  char name_s[256], sig_s[256];
  char *name_h = NULL, *sig_h = NULL;
  const char *name_p = NULL, *sig_p = NULL;
  jni_thread_t *t = jni_this();
  (void)env_ptr;
  if (!java_enter(t, &env)) {
    return NULL;
  }
  if (!jni_bytes_to_cstr(name, name_s, sizeof(name_s), &name_h, &name_p) ||
      !jni_bytes_to_cstr(sig, sig_s, sizeof(sig_s), &sig_h, &sig_p)) {
    jni_cstr_free(name_h);
    jni_cstr_free(sig_h);
    jni_tls.lookup_miss = 1;
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    mid = (*env)->GetMethodID(env, (jclass)unwrap(cls), name_p, sig_p);
    if ((*env)->ExceptionCheck(env) || mid == NULL) {
      (*env)->ExceptionClear(env);
      jni_tls.lookup_miss = 1;
      mid = NULL;
    }
  }
  jni_cstr_free(name_h);
  jni_cstr_free(sig_h);
  return (void *)mid;
}

MOONBIT_FFI_EXPORT
int32_t jni_method_is_null(void *method) { return method == NULL ? 1 : 0; }

MOONBIT_FFI_EXPORT
void *jni_new_string_utf(void *env_ptr, moonbit_bytes_t bytes) {
  JNIEnv *env;
  jstring s;
  int32_t blen;
  int32_t i = 0;
  jsize u16_len = 0;
  jchar stack_buf[256];
  jchar *u16_buf;
  jni_thread_t *t = jni_this();
  (void)env_ptr;
  if (!java_enter(t, &env)) {
    return NULL;
  }
  if (bytes == NULL) {
    return NULL;
  }
  blen = (int32_t)Moonbit_array_length(bytes);
  if (blen < 0) {
    return NULL;
  }
  if (blen <= (int32_t)(sizeof(stack_buf) / sizeof(stack_buf[0]))) {
    u16_buf = stack_buf;
  } else {
    u16_buf = (jchar *)malloc((size_t)blen * sizeof(jchar));
    if (u16_buf == NULL) {
      return NULL;
    }
  }
  while (i < blen) {
    uint8_t c0 = bytes[i];
    if (c0 < 0x80) {
      u16_buf[u16_len++] = (jchar)c0;
      i += 1;
    } else if ((c0 & 0xE0) == 0xC0 && i + 1 < blen) {
      uint32_t cp = ((uint32_t)(c0 & 0x1F) << 6) | (uint32_t)(bytes[i + 1] & 0x3F);
      u16_buf[u16_len++] = (jchar)cp;
      i += 2;
    } else if ((c0 & 0xF0) == 0xE0 && i + 2 < blen) {
      uint32_t cp = ((uint32_t)(c0 & 0x0F) << 12) |
                    ((uint32_t)(bytes[i + 1] & 0x3F) << 6) |
                    (uint32_t)(bytes[i + 2] & 0x3F);
      u16_buf[u16_len++] = (jchar)cp;
      i += 3;
    } else if ((c0 & 0xF8) == 0xF0 && i + 3 < blen) {
      uint32_t cp = ((uint32_t)(c0 & 0x07) << 18) |
                    ((uint32_t)(bytes[i + 1] & 0x3F) << 12) |
                    ((uint32_t)(bytes[i + 2] & 0x3F) << 6) |
                    (uint32_t)(bytes[i + 3] & 0x3F);
      if (cp >= 0x10000 && cp <= 0x10FFFF) {
        cp -= 0x10000;
        u16_buf[u16_len++] = (jchar)(0xD800 + (cp >> 10));
        u16_buf[u16_len++] = (jchar)(0xDC00 + (cp & 0x3FF));
      } else {
        u16_buf[u16_len++] = 0xFFFD;
      }
      i += 4;
    } else {
      u16_buf[u16_len++] = 0xFFFD;
      i += 1;
    }
  }
  {
    JNI_GIL_LEAF_SCOPE;
    s = (*env)->NewString(env, u16_buf, u16_len);
    if (u16_buf != stack_buf) {
      free(u16_buf);
    }
    if (stash(t, env) || s == NULL) {
      if (s != NULL) {
        (*env)->DeleteLocalRef(env, s);
      }
      return NULL;
    }
  }
  return wrap_local(env, s);
}

MOONBIT_FFI_EXPORT
void *jni_string_from_utf16(moonbit_string_t chars) {
  JNIEnv *env;
  jstring created;
  jsize n;
  jni_thread_t *t = jni_this();
  if (chars == NULL || !java_enter(t, &env)) {
    return NULL;
  }
  n = (jsize)Moonbit_array_length(chars);
  {
    JNI_GIL_LEAF_SCOPE;
    created = (*env)->NewString(env, chars, n);
    if (stash(t, env) || created == NULL) {
      if (created != NULL) {
        (*env)->DeleteLocalRef(env, created);
      }
      return NULL;
    }
  }
  return wrap_local(env, created);
}

/* A local java.lang.String for one call's argument slot (Args::set_string).
 * No global ref and no external object: the caller deletes it with
 * jni_delete_local right after the call. 0 when an exception is pending. */
MOONBIT_FFI_EXPORT
uint64_t jni_string_local(moonbit_string_t chars) {
  JNIEnv *env;
  jstring created;
  jsize n;
  jni_thread_t *t = jni_this();
  if (chars == NULL || !java_enter(t, &env)) {
    return 0;
  }
  n = (jsize)Moonbit_array_length(chars);
  {
    JNI_GIL_LEAF_SCOPE;
    created = (*env)->NewString(env, chars, n);
    if (stash(t, env)) {
      if (created != NULL) {
        (*env)->DeleteLocalRef(env, created);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)created;
}

/* DeleteLocalRef is safe with an exception pending. */
MOONBIT_FFI_EXPORT
void jni_delete_local(uint64_t bits) {
  JNIEnv *env;
  if (bits == 0) {
    return;
  }
  env = ensure_env(jni_this());
  if (env != NULL) {
    (*env)->DeleteLocalRef(env, (jobject)(uintptr_t)bits);
  }
}

MOONBIT_FFI_EXPORT
moonbit_string_t jni_string_to_utf16(void *obj) {
  JNIEnv *env;
  jstring text;
  jsize n = 0;
  int failed = 0;
  moonbit_string_t out;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return moonbit_make_string(0, 0);
  }
  text = (jstring)unwrap(obj);
  if (text == NULL) {
    return moonbit_make_string(0, 0);
  }
  {
    JNI_GIL_LEAF_SCOPE;
    n = (*env)->GetStringLength(env, text);
    if (stash(t, env) || n <= 0) {
      failed = 1;
    }
  }
  if (failed) {
    return moonbit_make_string(0, 0);
  }
  out = moonbit_make_string_raw(n);
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetStringRegion(env, text, 0, n, out);
    if (stash(t, env)) {
      failed = 1;
    }
  }
  if (failed) {
    moonbit_decref(out);
    return moonbit_make_string(0, 0);
  }
  return out;
}

_Static_assert(sizeof(jvalue) == 8, "jvalue must match jni_slot_t");

#define JNI_MAX_ARGS 32

static const jvalue *jni_prep(int64_t *slots, int32_t n) {
  if (n < 0 || n > JNI_MAX_ARGS) {
    fprintf(stderr, "jni: argument count out of range\n");
    abort();
  }
  if (n == 0) {
    return NULL;
  }
  if (slots == NULL || (int32_t)Moonbit_array_length(slots) < n) {
    fprintf(stderr, "jni: slots array shorter than argument count\n");
    abort();
  }
  return (const jvalue *)slots;
}

MOONBIT_FFI_EXPORT
void *jni_get_static_method(void *env_ptr, void *cls, moonbit_bytes_t name,
                            moonbit_bytes_t sig) {
  JNIEnv *env;
  jmethodID mid;
  char name_s[256], sig_s[256];
  char *name_h = NULL, *sig_h = NULL;
  const char *name_p = NULL, *sig_p = NULL;
  jni_thread_t *t = jni_this();
  (void)env_ptr;
  if (!java_enter(t, &env)) {
    return NULL;
  }
  if (!jni_bytes_to_cstr(name, name_s, sizeof(name_s), &name_h, &name_p) ||
      !jni_bytes_to_cstr(sig, sig_s, sizeof(sig_s), &sig_h, &sig_p)) {
    jni_cstr_free(name_h);
    jni_cstr_free(sig_h);
    jni_tls.lookup_miss = 1;
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    mid = (*env)->GetStaticMethodID(env, (jclass)unwrap(cls), name_p, sig_p);
    if ((*env)->ExceptionCheck(env) || mid == NULL) {
      (*env)->ExceptionClear(env);
      jni_tls.lookup_miss = 1;
      mid = NULL;
    }
  }
  jni_cstr_free(name_h);
  jni_cstr_free(sig_h);
  return (void *)mid;
}

MOONBIT_FFI_EXPORT
void jni_invoke_void(void *recv, void *method, int32_t n,
                     int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    (*env)->CallVoidMethodA(env, unwrap(recv), (jmethodID)method, args);
    stash(t, env);
  }
}

MOONBIT_FFI_EXPORT
void *jni_invoke_obj(void *recv, void *method, int32_t n,
                     int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallObjectMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_bool(void *recv, void *method, int32_t n,
                        int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jboolean v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallBooleanMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_byte(void *recv, void *method, int32_t n,
                        int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jbyte v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallByteMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_char(void *recv, void *method, int32_t n,
                        int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jchar v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallCharMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)(uint16_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_i16(void *recv, void *method, int32_t n,
                       int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jshort v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallShortMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_i32(void *recv, void *method, int32_t n,
                       int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jint v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallIntMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
int64_t jni_invoke_i64(void *recv, void *method, int32_t n,
                       int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jlong v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallLongMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
float jni_invoke_f32(void *recv, void *method, int32_t n,
                      int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jfloat v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallFloatMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
double jni_invoke_f64(void *recv, void *method, int32_t n,
                      int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jdouble v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallDoubleMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
void jni_invoke_static_void(void *cls, void *method, int32_t n,
                            int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    (*env)->CallStaticVoidMethodA(env, (jclass)unwrap(cls), (jmethodID)method,
                                  args);
    stash(t, env);
  }
}

/* String returns (MemberCell::invoke_string): the result stays a local ref,
 * converted and deleted by jni_local_take_string, so no global ref or
 * external object is made. 0 for null or a stashed exception. */
MOONBIT_FFI_EXPORT
uint64_t jni_invoke_obj_bits(void *recv, void *method, int32_t n,
                             int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallObjectMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)obj;
}

MOONBIT_FFI_EXPORT
uint64_t jni_invoke_static_obj_bits(void *cls, void *method, int32_t n,
                                    int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallStaticObjectMethodA(env, (jclass)unwrap(cls),
                                           (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)obj;
}

/* The UTF-16 contents of local jstring `bits` (non-zero), which is deleted. */
MOONBIT_FFI_EXPORT
moonbit_string_t jni_local_take_string(uint64_t bits) {
  jni_thread_t *t = jni_this();
  JNIEnv *env = ensure_env(t);
  jstring text = (jstring)(uintptr_t)bits;
  jsize n = 0;
  int failed = 0;
  moonbit_string_t out;
  if (env == NULL) {
    return moonbit_make_string(0, 0);
  }
  {
    JNI_GIL_LEAF_SCOPE;
    n = (*env)->GetStringLength(env, text);
    if (stash(t, env) || n <= 0) {
      (*env)->DeleteLocalRef(env, text);
      failed = 1;
    }
  }
  if (failed) {
    return moonbit_make_string(0, 0);
  }
  out = moonbit_make_string_raw(n);
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetStringRegion(env, text, 0, n, out);
    (*env)->DeleteLocalRef(env, text);
    if (stash(t, env)) {
      failed = 1;
    }
  }
  if (failed) {
    moonbit_decref(out);
    return moonbit_make_string(0, 0);
  }
  return out;
}

MOONBIT_FFI_EXPORT
void *jni_invoke_static_obj(void *cls, void *method, int32_t n,
                            int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallStaticObjectMethodA(env, (jclass)unwrap(cls),
                                           (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

MOONBIT_FFI_EXPORT
void *jni_invoke_static_local(void *cls, void *method, int32_t n,
                              int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallStaticObjectMethodA(env, (jclass)unwrap(cls),
                                           (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return obj;
}

MOONBIT_FFI_EXPORT
int32_t jni_push_local_frame(int32_t capacity) {
  JNIEnv *env = ensure_env(jni_this());
  if (env == NULL) {
    return 0;
  }
  if (capacity < 1) {
    capacity = 1;
  }
  /* The capacity is a hint: when ART cannot reserve it, PushLocalFrame
   * throws OutOfMemoryError. Clear it and ask for less (the frame still
   * holds every local the table allows); costs nothing on success. */
  while ((*env)->PushLocalFrame(env, capacity) != 0) {
    (*env)->ExceptionClear(env);
    if (capacity <= 16) {
      return 0;
    }
    capacity /= 2;
  }
  return 1;
}

MOONBIT_FFI_EXPORT
void jni_pop_local_frame(void) {
  JNIEnv *env = ensure_env(jni_this());
  if (env == NULL) {
    return;
  }
  (*env)->PopLocalFrame(env, NULL);
}

MOONBIT_FFI_EXPORT
void *jni_promote_local(void *local) {
  JNIEnv *env = ensure_env(jni_this());
  if (env == NULL || local == NULL) {
    return NULL;
  }
  return wrap_local(env, (jobject)local);
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_static_bool(void *cls, void *method,
                               int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jboolean v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticBooleanMethodA(env, (jclass)unwrap(cls),
                                         (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_static_byte(void *cls, void *method,
                               int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jbyte v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticByteMethodA(env, (jclass)unwrap(cls),
                                      (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_static_char(void *cls, void *method,
                               int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jchar v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticCharMethodA(env, (jclass)unwrap(cls),
                                      (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)(uint16_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_static_i16(void *cls, void *method,
                              int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jshort v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticShortMethodA(env, (jclass)unwrap(cls),
                                       (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_static_i32(void *cls, void *method,
                              int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jint v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticIntMethodA(env, (jclass)unwrap(cls), (jmethodID)method,
                                     args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
int64_t jni_invoke_static_i64(void *cls, void *method,
                              int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jlong v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticLongMethodA(env, (jclass)unwrap(cls),
                                      (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
float jni_invoke_static_f32(void *cls, void *method, int32_t n,
                             int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jfloat v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticFloatMethodA(env, (jclass)unwrap(cls),
                                       (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
double jni_invoke_static_f64(void *cls, void *method, int32_t n,
                             int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jdouble v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticDoubleMethodA(env, (jclass)unwrap(cls),
                                        (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
void *jni_invoke_new(void *cls, void *method, int32_t n,
                     int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->NewObjectA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

/* Direct zero-Args and 1-arg fast invokers (stack jvalue / NULL, #borrow JObject). */
static inline void call_void_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    (*env)->CallVoidMethodA(env, unwrap(recv), (jmethodID)method, args);
    stash(t, env);
  }
}

static inline void *call_obj_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallObjectMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

static inline uint64_t call_obj_bits_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallObjectMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)obj;
}

static inline int32_t call_bool_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jboolean v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallBooleanMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v ? 1 : 0;
}

static inline int32_t call_byte_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jbyte v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallByteMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

static inline int32_t call_char_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jchar v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallCharMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)(uint16_t)v;
}

static inline int32_t call_i16_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jshort v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallShortMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

static inline int32_t call_i32_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jint v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallIntMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline int64_t call_i64_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jlong v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallLongMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline float call_f32_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jfloat v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallFloatMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline double call_f64_a(void *recv, void *method, const jvalue *args) {
  JNIEnv *env;
  jdouble v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallDoubleMethodA(env, unwrap(recv), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline void call_static_void_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    (*env)->CallStaticVoidMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    stash(t, env);
  }
}

static inline void *call_static_obj_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallStaticObjectMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

static inline uint64_t call_static_obj_bits_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallStaticObjectMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)obj;
}

static inline int32_t call_static_bool_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jboolean v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticBooleanMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v ? 1 : 0;
}

static inline int32_t call_static_byte_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jbyte v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticByteMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

static inline int32_t call_static_char_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jchar v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticCharMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)(uint16_t)v;
}

static inline int32_t call_static_i16_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jshort v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticShortMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

static inline int32_t call_static_i32_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jint v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticIntMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline int64_t call_static_i64_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jlong v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticLongMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline float call_static_f32_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jfloat v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticFloatMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline double call_static_f64_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jdouble v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallStaticDoubleMethodA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static inline void *call_new_a(void *cls, void *method, const jvalue *args) {
  JNIEnv *env;
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->NewObjectA(env, (jclass)unwrap(cls), (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

/* 0-arg direct invokers */
MOONBIT_FFI_EXPORT void jni_invoke_void_0(void *recv, void *method) { call_void_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT void *jni_invoke_obj_0(void *recv, void *method) { return call_obj_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT uint64_t jni_invoke_obj_bits_0(void *recv, void *method) { return call_obj_bits_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_bool_0(void *recv, void *method) { return call_bool_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_byte_0(void *recv, void *method) { return call_byte_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_char_0(void *recv, void *method) { return call_char_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_i16_0(void *recv, void *method) { return call_i16_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_i32_0(void *recv, void *method) { return call_i32_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT int64_t jni_invoke_i64_0(void *recv, void *method) { return call_i64_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT float jni_invoke_f32_0(void *recv, void *method) { return call_f32_a(recv, method, NULL); }
MOONBIT_FFI_EXPORT double jni_invoke_f64_0(void *recv, void *method) { return call_f64_a(recv, method, NULL); }

MOONBIT_FFI_EXPORT void jni_invoke_static_void_0(void *cls, void *method) { call_static_void_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT void *jni_invoke_static_obj_0(void *cls, void *method) { return call_static_obj_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT uint64_t jni_invoke_static_obj_bits_0(void *cls, void *method) { return call_static_obj_bits_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_bool_0(void *cls, void *method) { return call_static_bool_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_byte_0(void *cls, void *method) { return call_static_byte_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_char_0(void *cls, void *method) { return call_static_char_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_i16_0(void *cls, void *method) { return call_static_i16_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_i32_0(void *cls, void *method) { return call_static_i32_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT int64_t jni_invoke_static_i64_0(void *cls, void *method) { return call_static_i64_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT float jni_invoke_static_f32_0(void *cls, void *method) { return call_static_f32_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT double jni_invoke_static_f64_0(void *cls, void *method) { return call_static_f64_a(cls, method, NULL); }
MOONBIT_FFI_EXPORT void *jni_invoke_new_0(void *cls, void *method) { return call_new_a(cls, method, NULL); }

/* 1-arg direct invokers (stack jvalue) */
MOONBIT_FFI_EXPORT void jni_invoke_void_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_i64(void *recv, void *method, int64_t a0) {
  jvalue a = {0}; a.j = a0; call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_f32(void *recv, void *method, float a0) {
  jvalue a = {0}; a.f = a0; call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_f64(void *recv, void *method, double a0) {
  jvalue a = {0}; a.d = a0; call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_bool(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.z = a0 ? JNI_TRUE : JNI_FALSE; call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); call_void_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_obj_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_i64(void *recv, void *method, int64_t a0) {
  jvalue a = {0}; a.j = a0; return call_obj_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_obj_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_obj_bits_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_obj_bits_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_obj_bits_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_obj_bits_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_bool_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_bool_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_bool_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_bool_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_i32_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_i32_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_i32_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_i32_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int64_t jni_invoke_i64_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_i64_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int64_t jni_invoke_i64_obj(void *recv, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_i64_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT float jni_invoke_f32_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_f32_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT double jni_invoke_f64_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_f64_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_char_i32(void *recv, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_char_a(recv, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_new_i32(void *cls, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_new_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_new_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_new_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_static_void_i32(void *cls, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; call_static_void_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT void jni_invoke_static_void_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); call_static_void_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_static_obj_i32(void *cls, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_static_obj_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_static_obj_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_static_obj_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_static_obj_bits_i32(void *cls, void *method, int32_t a0) {
  jvalue a = {0}; a.i = a0; return call_static_obj_bits_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_static_obj_bits_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_static_obj_bits_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_bool_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_static_bool_a(cls, method, &a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_static_i32_obj(void *cls, void *method, void *a0) {
  jvalue a = {0}; a.l = unwrap(a0); return call_static_i32_a(cls, method, &a);
}

/* 2..5-arg direct invokers (stack jvalue[], zero Args/FixedArray allocation) */
MOONBIT_FFI_EXPORT void jni_invoke_void_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].i = a1; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_i32_f32(void *recv, void *method, int32_t a0, float a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].f = a1; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_f32_f32(void *recv, void *method, float a0, float a1) {
  jvalue a[2] = {{0}}; a[0].f = a0; a[1].f = a1; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_i32_obj(void *recv, void *method, int32_t a0, void *a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].l = unwrap(a1); call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_obj_i32(void *recv, void *method, void *a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].i = a1; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_obj_obj(void *recv, void *method, void *a0, void *a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].l = unwrap(a1); call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_i32_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].i = a1; return call_i32_a(recv, method, a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_i32_obj_i32(void *recv, void *method, void *a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].i = a1; return call_i32_a(recv, method, a);
}
MOONBIT_FFI_EXPORT int32_t jni_invoke_bool_obj_bool(void *recv, void *method, void *a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].z = a1 ? JNI_TRUE : JNI_FALSE; return call_bool_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].i = a1; return call_obj_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_i32_obj(void *recv, void *method, int32_t a0, void *a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].l = unwrap(a1); return call_obj_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void *jni_invoke_obj_obj_obj(void *recv, void *method, void *a0, void *a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].l = unwrap(a1); return call_obj_a(recv, method, a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_obj_bits_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) {
  jvalue a[2] = {{0}}; a[0].i = a0; a[1].i = a1; return call_obj_bits_a(recv, method, a);
}
MOONBIT_FFI_EXPORT uint64_t jni_invoke_obj_bits_obj_obj(void *recv, void *method, void *a0, void *a1) {
  jvalue a[2] = {{0}}; a[0].l = unwrap(a0); a[1].l = unwrap(a1); return call_obj_bits_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_obj_i32_i32(void *recv, void *method, void *a0, int32_t a1, int32_t a2) {
  jvalue a[3] = {{0}}; a[0].l = unwrap(a0); a[1].i = a1; a[2].i = a2; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_i32_i32_i32_i32(void *recv, void *method, int32_t a0, int32_t a1, int32_t a2, int32_t a3) {
  jvalue a[4] = {{0}}; a[0].i = a0; a[1].i = a1; a[2].i = a2; a[3].i = a3; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_f32_f32_f32_f32(void *recv, void *method, float a0, float a1, float a2, float a3) {
  jvalue a[4] = {{0}}; a[0].f = a0; a[1].f = a1; a[2].f = a2; a[3].f = a3; call_void_a(recv, method, a);
}
MOONBIT_FFI_EXPORT void jni_invoke_void_f32_f32_f32_f32_obj(void *recv, void *method, float a0, float a1, float a2, float a3, void *a4) {
  jvalue a[5] = {{0}}; a[0].f = a0; a[1].f = a1; a[2].f = a2; a[3].f = a3; a[4].l = unwrap(a4); call_void_a(recv, method, a);
}

MOONBIT_FFI_EXPORT
void jni_invoke_nonvirtual_void(void *recv, void *cls, void *method,
                                int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    (*env)->CallNonvirtualVoidMethodA(env, unwrap(recv), super_c,
                                      (jmethodID)method, args);
    stash(t, env);
  }
}

MOONBIT_FFI_EXPORT
void *jni_invoke_nonvirtual_obj(void *recv, void *cls, void *method,
                                int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return NULL;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallNonvirtualObjectMethodA(env, unwrap(recv), super_c,
                                                (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  return wrap_local(env, obj);
}

MOONBIT_FFI_EXPORT
uint64_t jni_invoke_nonvirtual_obj_bits(void *recv, void *cls, void *method,
                                        int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jobject obj;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    obj = (*env)->CallNonvirtualObjectMethodA(env, unwrap(recv), super_c,
                                                (jmethodID)method, args);
    if (stash(t, env)) {
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)obj;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_nonvirtual_bool(void *recv, void *cls, void *method,
                                   int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jboolean v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualBooleanMethodA(env, unwrap(recv), super_c,
                                             (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_nonvirtual_byte(void *recv, void *cls, void *method,
                                   int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jbyte v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualByteMethodA(env, unwrap(recv), super_c,
                                          (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_nonvirtual_char(void *recv, void *cls, void *method,
                                   int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jchar v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualCharMethodA(env, unwrap(recv), super_c,
                                          (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)(uint16_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_nonvirtual_i16(void *recv, void *cls, void *method,
                                  int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jshort v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualShortMethodA(env, unwrap(recv), super_c,
                                           (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return (int32_t)v;
}

MOONBIT_FFI_EXPORT
int32_t jni_invoke_nonvirtual_i32(void *recv, void *cls, void *method,
                                  int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jint v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualIntMethodA(env, unwrap(recv), super_c,
                                         (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
int64_t jni_invoke_nonvirtual_i64(void *recv, void *cls, void *method,
                                  int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jlong v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualLongMethodA(env, unwrap(recv), super_c,
                                          (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
float jni_invoke_nonvirtual_f32(void *recv, void *cls, void *method,
                                int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jfloat v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualFloatMethodA(env, unwrap(recv), super_c,
                                           (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

MOONBIT_FFI_EXPORT
double jni_invoke_nonvirtual_f64(void *recv, void *cls, void *method,
                                 int32_t n, int64_t *slots) {
  JNIEnv *env;
  const jvalue *args;
  jclass super_c = (jclass)unwrap(cls);
  jdouble v;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env) || super_c == NULL || method == NULL) {
    return 0;
  }
  args = jni_prep(slots, n);
  {
    JNI_GIL_RELEASE_SCOPE;
    jni_count_tick();
    v = (*env)->CallNonvirtualDoubleMethodA(env, unwrap(recv), super_c,
                                            (jmethodID)method, args);
    if (stash(t, env)) {
      return 0;
    }
  }
  return v;
}

static int probe_method(JNIEnv *env, jclass cls, const char *name,
                        const char *sig, int is_static) {
  jmethodID mid;
  if (is_static) {
    mid = (*env)->GetStaticMethodID(env, cls, name, sig);
  } else {
    mid = (*env)->GetMethodID(env, cls, name, sig);
  }
  if ((*env)->ExceptionCheck(env) || mid == NULL) {
    (*env)->ExceptionClear(env);
    return 0;
  }
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t jni_member_available(moonbit_bytes_t owner, moonbit_bytes_t name,
                             moonbit_bytes_t sig, int32_t is_static) {
  jni_thread_t *t = jni_this();
  JNIEnv *env;
  jclass cls;
  char owner_s[256], name_s[256], sig_s[256];
  char *owner_h = NULL, *name_h = NULL, *sig_h = NULL;
  const char *owner_p = NULL, *name_p = NULL, *sig_p = NULL;
  int ok;
  if (t->is_short) {
    return 0;
  }
  if (!jni_bytes_to_cstr(owner, owner_s, sizeof(owner_s), &owner_h, &owner_p) ||
      !jni_bytes_to_cstr(name, name_s, sizeof(name_s), &name_h, &name_p) ||
      !jni_bytes_to_cstr(sig, sig_s, sizeof(sig_s), &sig_h, &sig_p)) {
    jni_cstr_free(owner_h);
    jni_cstr_free(name_h);
    jni_cstr_free(sig_h);
    return 0;
  }
  env = env_require();
  {
    JNI_GIL_RELEASE_SCOPE;
    cls = jni_find_class_any(env, owner_p);
    ok = 0;
    if (cls != NULL) {
      ok = probe_method(env, cls, name_p, sig_p, is_static);
      (*env)->DeleteLocalRef(env, cls);
    }
  }
  jni_cstr_free(owner_h);
  jni_cstr_free(name_h);
  jni_cstr_free(sig_h);
  return ok ? 1 : 0;
}

struct jni_find_result {
  int ok;
  moonbit_bytes_t name;
};

static void *find_on_thread(void *arg) {
  struct jni_find_result *result = (struct jni_find_result *)arg;
  void *cls;
  JNI_GIL_HOLD_SCOPE;
  cls = jni_find_class(NULL, result->name);
  result->ok = cls != NULL;
  if (cls != NULL) {
    moonbit_decref(cls);
  }
  return NULL;
}

MOONBIT_FFI_EXPORT
int32_t jni_test_find_app_class(moonbit_bytes_t name) {
  pthread_t thread;
  struct jni_find_result result;
  int32_t token;
  result.name = name;
  result.ok = 0;
  jni_gil_source_inc();
  token = jni_gil_release();
  if (pthread_create(&thread, NULL, find_on_thread, &result) != 0) {
    jni_gil_restore(token);
    jni_gil_source_dec();
    fprintf(stderr, "jni: pthread_create failed\n");
    abort();
  }
  pthread_join(thread, NULL);
  jni_gil_restore(token);
  jni_gil_source_dec();
  return result.ok ? 1 : 0;
}



MOONBIT_FFI_EXPORT
int32_t jni_bench_static_i(void *cls, void *method) {
  JNIEnv *env;
  jint value;
  jni_thread_t *t = jni_this();
  if (!java_enter(t, &env)) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    /* The bench passes a raw jclass, not a MoonBit external object. */
    jni_count_tick();
    value = (*env)->CallStaticIntMethodA(env, (jclass)cls, (jmethodID)method,
                                          NULL);
    if (stash(t, env)) {
      return 0;
    }
  }
  return value;
}

static void jni_marker_finalize(void *p) { (void)p; }

void *jni_marker_object(void) {
  void **p = (void **)moonbit_make_external_object(jni_marker_finalize,
                                                   sizeof(void *));
  *p = NULL;
  return p;
}

int32_t jni_device_test_enabled(void) { return 1; }

#else

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>

#include "moonbit.h"

static pthread_mutex_t g_host_gil = PTHREAD_MUTEX_INITIALIZER;
static _Thread_local int g_host_gil_depth = 0;

/* Match Android main/test thread entry: hold the host GIL on the main thread
 * so spawned worker threads (run_blocking / async_spawn_thread) never touch
 * MoonBit's single-threaded Perceus RC heap concurrently with the main thread. */
__attribute__((constructor)) static void jni_host_gil_boot(void) {
  pthread_mutex_lock(&g_host_gil);
  g_host_gil_depth = 1;
}

static void jni_marker_finalize(void *p) { (void)p; }

void *jni_marker_object(void) {
  void **p = (void **)moonbit_make_external_object(jni_marker_finalize,
                                                   sizeof(void *));
  *p = NULL;
  return p;
}

void *jni_ensure_env(void) { return NULL; }

int32_t jni_gil_hold(void) {
  if (g_host_gil_depth > 0) {
    g_host_gil_depth += 1;
    return 0;
  }
  pthread_mutex_lock(&g_host_gil);
  g_host_gil_depth = 1;
  return 1;
}

void jni_gil_unhold(int32_t acquired) {
  (void)acquired;
  if (g_host_gil_depth > 0) {
    g_host_gil_depth -= 1;
    if (g_host_gil_depth == 0) {
      pthread_mutex_unlock(&g_host_gil);
    }
  }
}

void jni_gil_unhold_ptr(int32_t *acquired) { jni_gil_unhold(*acquired); }

static void jni_host_only(const char *fn) {
  fprintf(stderr, "jni: %s is Android-only\n", fn);
  abort();
}

int32_t jni_device_test_enabled(void) { return 0; }

int32_t jni_is_realtime_thread(void) { return 0; }

/* No device on the host: every require_api passes. */
int32_t jni_device_api(void) { return 10000; }

int32_t jni_call_count(void) { return -1; }
void jni_call_reset(void) {}

void jni_gil_enter(void) { jni_host_only("jni_gil_enter"); }
/* Host: the GIL is a plain mutex held by the main thread, so sources only
 * need counting (gil_source_count() parity with Android). */
static int64_t g_host_gil_sources = 0;
void jni_gil_source_inc(void) {
  __atomic_fetch_add(&g_host_gil_sources, 1, __ATOMIC_ACQ_REL);
}
void jni_gil_source_dec(void) {
  __atomic_fetch_sub(&g_host_gil_sources, 1, __ATOMIC_ACQ_REL);
}
int64_t jni_gil_source_count(void) {
  return __atomic_load_n(&g_host_gil_sources, __ATOMIC_ACQUIRE);
}
int32_t jni_gil_release(void) {
  int32_t saved = g_host_gil_depth;
  if (saved <= 0) {
    return 0;
  }
  g_host_gil_depth = 0;
  pthread_mutex_unlock(&g_host_gil);
  return saved;
}
void jni_gil_restore(int32_t token) {
  if (token <= 0 || g_host_gil_depth > 0) {
    return;
  }
  pthread_mutex_lock(&g_host_gil);
  g_host_gil_depth = token;
}
void jni_gil_restore_ptr(int32_t *token) { jni_gil_restore(*token); }
int32_t jni_gil_leaf_release(void) { return 0; }
void jni_gil_ping(void) {}
int32_t jni_gil_touch(int32_t x) { return x; }
void jni_gil_wait_reset(void) {}
void jni_gil_wait_arm(int32_t on) { (void)on; }
int32_t jni_gil_wait_count(void) { return 0; }
int64_t jni_gil_wait_pct(int32_t pct) {
  (void)pct;
  return -1;
}
void jni_gil_exit(void) { jni_host_only("jni_gil_exit"); }
void jni_bind_vm(void *env) { (void)env; jni_host_only("jni_bind_vm"); }
void jni_env_enter(void *env) { (void)env; jni_host_only("jni_env_enter"); }
void jni_env_leave(void) { jni_host_only("jni_env_leave"); }
void *jni_env_current(void) { jni_host_only("jni_env_current"); return 0; }
int32_t jni_env_is_bound(void) { jni_host_only("jni_env_is_bound"); return 0; }
void *jni_promote(void *env, void *local) {
  (void)env; (void)local; jni_host_only("jni_promote"); return 0;
}
int32_t jni_failed(void) { jni_host_only("jni_failed"); return 0; }
void *jni_take_exception(void) { jni_host_only("jni_take_exception"); return 0; }
int32_t jni_is_null(void *p) { return p == NULL ? 1 : 0; }
void *jni_assume_object(void *p) { jni_host_only("jni_assume_object"); return p; }
void *jni_find_class(void *env, void *name) {
  (void)env; (void)name; jni_host_only("jni_find_class"); return 0;
}
void *jni_get_object_class(void *env, void *obj) {
  (void)env; (void)obj; jni_host_only("jni_get_object_class"); return 0;
}
void *jni_get_method(void *env, void *cls, void *name, void *sig) {
  (void)env; (void)cls; (void)name; (void)sig;
  jni_host_only("jni_get_method"); return 0;
}
int32_t jni_method_is_null(void *method) {
  (void)method; jni_host_only("jni_method_is_null"); return 0;
}
void *jni_new_string_utf(void *env, void *bytes) {
  (void)env; (void)bytes; jni_host_only("jni_new_string_utf"); return 0;
}
void *jni_get_static_method(void *env, void *cls, void *name, void *sig) {
  (void)env; (void)cls; (void)name; (void)sig;
  jni_host_only("jni_get_static_method"); return 0;
}
void jni_invoke_void(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_void");
}
void *jni_invoke_obj(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_obj"); return 0;
}
int32_t jni_invoke_bool(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_bool"); return 0;
}
int32_t jni_invoke_byte(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_byte"); return 0;
}
int32_t jni_invoke_char(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_char"); return 0;
}
int32_t jni_invoke_i16(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_i16"); return 0;
}
int32_t jni_invoke_i32(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_i32"); return 0;
}
int64_t jni_invoke_i64(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_i64"); return 0;
}
float jni_invoke_f32(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_f32"); return 0;
}
double jni_invoke_f64(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_f64"); return 0;
}
void jni_invoke_static_void(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_void");
}
void *jni_invoke_static_obj(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_obj"); return 0;
}
uint64_t jni_invoke_obj_bits(void *recv, void *method, int32_t n, void *buf) {
  (void)recv; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_obj_bits"); return 0;
}
uint64_t jni_invoke_static_obj_bits(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_obj_bits"); return 0;
}
moonbit_string_t jni_local_take_string(uint64_t bits) {
  (void)bits;
  jni_host_only("jni_local_take_string");
  return moonbit_make_string(0, 0);
}
void *jni_invoke_static_local(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_local"); return 0;
}
int32_t jni_push_local_frame(int32_t capacity) {
  (void)capacity;
  jni_host_only("jni_push_local_frame");
  return 0;
}
void jni_pop_local_frame(void) { jni_host_only("jni_pop_local_frame"); }
void *jni_promote_local(void *local) {
  (void)local;
  jni_host_only("jni_promote_local");
  return 0;
}
int32_t jni_invoke_static_bool(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_bool"); return 0;
}
int32_t jni_invoke_static_byte(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_byte"); return 0;
}
int32_t jni_invoke_static_char(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_char"); return 0;
}
int32_t jni_invoke_static_i16(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_i16"); return 0;
}
int32_t jni_invoke_static_i32(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_i32"); return 0;
}
int64_t jni_invoke_static_i64(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_i64"); return 0;
}
float jni_invoke_static_f32(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_f32"); return 0;
}
double jni_invoke_static_f64(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_static_f64"); return 0;
}
void *jni_invoke_new(void *cls, void *method, int32_t n, void *buf) {
  (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_new"); return 0;
}
void jni_invoke_void_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_void_0"); }
void *jni_invoke_obj_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_obj_0"); return 0; }
uint64_t jni_invoke_obj_bits_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_obj_bits_0"); return 0; }
int32_t jni_invoke_bool_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_bool_0"); return 0; }
int32_t jni_invoke_byte_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_byte_0"); return 0; }
int32_t jni_invoke_char_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_char_0"); return 0; }
int32_t jni_invoke_i16_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_i16_0"); return 0; }
int32_t jni_invoke_i32_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_i32_0"); return 0; }
int64_t jni_invoke_i64_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_i64_0"); return 0; }
float jni_invoke_f32_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_f32_0"); return 0; }
double jni_invoke_f64_0(void *recv, void *method) { (void)recv; (void)method; jni_host_only("jni_invoke_f64_0"); return 0; }
void jni_invoke_static_void_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_void_0"); }
void *jni_invoke_static_obj_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_obj_0"); return 0; }
uint64_t jni_invoke_static_obj_bits_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_obj_bits_0"); return 0; }
int32_t jni_invoke_static_bool_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_bool_0"); return 0; }
int32_t jni_invoke_static_byte_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_byte_0"); return 0; }
int32_t jni_invoke_static_char_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_char_0"); return 0; }
int32_t jni_invoke_static_i16_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_i16_0"); return 0; }
int32_t jni_invoke_static_i32_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_i32_0"); return 0; }
int64_t jni_invoke_static_i64_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_i64_0"); return 0; }
float jni_invoke_static_f32_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_f32_0"); return 0; }
double jni_invoke_static_f64_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_static_f64_0"); return 0; }
void *jni_invoke_new_0(void *cls, void *method) { (void)cls; (void)method; jni_host_only("jni_invoke_new_0"); return 0; }
void jni_invoke_void_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_i32"); }
void jni_invoke_void_i64(void *recv, void *method, int64_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_i64"); }
void jni_invoke_void_f32(void *recv, void *method, float a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_f32"); }
void jni_invoke_void_f64(void *recv, void *method, double a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_f64"); }
void jni_invoke_void_bool(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_bool"); }
void jni_invoke_void_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_void_obj"); }
void *jni_invoke_obj_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_obj_i32"); return 0; }
void *jni_invoke_obj_i64(void *recv, void *method, int64_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_obj_i64"); return 0; }
void *jni_invoke_obj_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_obj_obj"); return 0; }
uint64_t jni_invoke_obj_bits_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_obj_bits_i32"); return 0; }
uint64_t jni_invoke_obj_bits_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_obj_bits_obj"); return 0; }
int32_t jni_invoke_bool_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_bool_i32"); return 0; }
int32_t jni_invoke_bool_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_bool_obj"); return 0; }
int32_t jni_invoke_i32_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_i32_i32"); return 0; }
int32_t jni_invoke_i32_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_i32_obj"); return 0; }
int64_t jni_invoke_i64_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_i64_i32"); return 0; }
int64_t jni_invoke_i64_obj(void *recv, void *method, void *a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_i64_obj"); return 0; }
float jni_invoke_f32_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_f32_i32"); return 0; }
double jni_invoke_f64_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_f64_i32"); return 0; }
int32_t jni_invoke_char_i32(void *recv, void *method, int32_t a0) { (void)recv; (void)method; (void)a0; jni_host_only("jni_invoke_char_i32"); return 0; }
void *jni_invoke_new_i32(void *cls, void *method, int32_t a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_new_i32"); return 0; }
void *jni_invoke_new_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_new_obj"); return 0; }
void jni_invoke_static_void_i32(void *cls, void *method, int32_t a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_void_i32"); }
void jni_invoke_static_void_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_void_obj"); }
void *jni_invoke_static_obj_i32(void *cls, void *method, int32_t a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_obj_i32"); return 0; }
void *jni_invoke_static_obj_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_obj_obj"); return 0; }
uint64_t jni_invoke_static_obj_bits_i32(void *cls, void *method, int32_t a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_obj_bits_i32"); return 0; }
uint64_t jni_invoke_static_obj_bits_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_obj_bits_obj"); return 0; }
int32_t jni_invoke_static_bool_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_bool_obj"); return 0; }
int32_t jni_invoke_static_i32_obj(void *cls, void *method, void *a0) { (void)cls; (void)method; (void)a0; jni_host_only("jni_invoke_static_i32_obj"); return 0; }
void jni_invoke_void_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_i32_i32"); }
void jni_invoke_void_i32_f32(void *recv, void *method, int32_t a0, float a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_i32_f32"); }
void jni_invoke_void_f32_f32(void *recv, void *method, float a0, float a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_f32_f32"); }
void jni_invoke_void_i32_obj(void *recv, void *method, int32_t a0, void *a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_i32_obj"); }
void jni_invoke_void_obj_i32(void *recv, void *method, void *a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_obj_i32"); }
void jni_invoke_void_obj_obj(void *recv, void *method, void *a0, void *a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_void_obj_obj"); }
int32_t jni_invoke_i32_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_i32_i32_i32"); return 0; }
int32_t jni_invoke_i32_obj_i32(void *recv, void *method, void *a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_i32_obj_i32"); return 0; }
int32_t jni_invoke_bool_obj_bool(void *recv, void *method, void *a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_bool_obj_bool"); return 0; }
void *jni_invoke_obj_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_obj_i32_i32"); return 0; }
void *jni_invoke_obj_i32_obj(void *recv, void *method, int32_t a0, void *a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_obj_i32_obj"); return 0; }
void *jni_invoke_obj_obj_obj(void *recv, void *method, void *a0, void *a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_obj_obj_obj"); return 0; }
uint64_t jni_invoke_obj_bits_i32_i32(void *recv, void *method, int32_t a0, int32_t a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_obj_bits_i32_i32"); return 0; }
uint64_t jni_invoke_obj_bits_obj_obj(void *recv, void *method, void *a0, void *a1) { (void)recv; (void)method; (void)a0; (void)a1; jni_host_only("jni_invoke_obj_bits_obj_obj"); return 0; }
void jni_invoke_void_obj_i32_i32(void *recv, void *method, void *a0, int32_t a1, int32_t a2) { (void)recv; (void)method; (void)a0; (void)a1; (void)a2; jni_host_only("jni_invoke_void_obj_i32_i32"); }
void jni_invoke_void_i32_i32_i32_i32(void *recv, void *method, int32_t a0, int32_t a1, int32_t a2, int32_t a3) { (void)recv; (void)method; (void)a0; (void)a1; (void)a2; (void)a3; jni_host_only("jni_invoke_void_i32_i32_i32_i32"); }
void jni_invoke_void_f32_f32_f32_f32(void *recv, void *method, float a0, float a1, float a2, float a3) { (void)recv; (void)method; (void)a0; (void)a1; (void)a2; (void)a3; jni_host_only("jni_invoke_void_f32_f32_f32_f32"); }
void jni_invoke_void_f32_f32_f32_f32_obj(void *recv, void *method, float a0, float a1, float a2, float a3, void *a4) { (void)recv; (void)method; (void)a0; (void)a1; (void)a2; (void)a3; (void)a4; jni_host_only("jni_invoke_void_f32_f32_f32_f32_obj"); }
void jni_invoke_nonvirtual_void(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_void");
}
void *jni_invoke_nonvirtual_obj(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_obj"); return 0;
}
uint64_t jni_invoke_nonvirtual_obj_bits(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_obj_bits"); return 0;
}
int32_t jni_invoke_nonvirtual_bool(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_bool"); return 0;
}
int32_t jni_invoke_nonvirtual_byte(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_byte"); return 0;
}
int32_t jni_invoke_nonvirtual_char(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_char"); return 0;
}
int32_t jni_invoke_nonvirtual_i16(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_i16"); return 0;
}
int32_t jni_invoke_nonvirtual_i32(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_i32"); return 0;
}
int64_t jni_invoke_nonvirtual_i64(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_i64"); return 0;
}
float jni_invoke_nonvirtual_f32(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_f32"); return 0;
}
double jni_invoke_nonvirtual_f64(void *recv, void *cls, void *method, int32_t n, void *buf) {
  (void)recv; (void)cls; (void)method; (void)n; (void)buf;
  jni_host_only("jni_invoke_nonvirtual_f64"); return 0;
}
void jni_abort_member(void *kind, void *owner, void *name, void *sig) {
  (void)kind; (void)owner; (void)name; (void)sig;
  jni_host_only("jni_abort_member");
}
void jni_abort_null(void) { jni_host_only("jni_abort_null"); }
int32_t jni_lookup_miss(void) { return 0; }
int32_t jni_is_short(void) { return 0; }
int32_t jni_member_available(void *owner, void *name, void *sig, int32_t is_static) {
  (void)owner; (void)name; (void)sig; (void)is_static;
  jni_host_only("jni_member_available");
  return 0;
}
int32_t jni_live_globals(void) { return 0; }
int32_t jni_test_find_app_class(void *name) {
  (void)name;
  return 0;
}
int32_t jni_test_nested_gil(void) { return 0; }
void *jni_string_from_utf16(void *chars) {
  (void)chars;
  jni_host_only("jni_string_from_utf16");
  return 0;
}
uint64_t jni_string_local(void *chars) {
  (void)chars;
  jni_host_only("jni_string_local");
  return 0;
}
void jni_delete_local(uint64_t bits) { (void)bits; }
moonbit_string_t jni_string_to_utf16(void *obj) {
  (void)obj;
  jni_host_only("jni_string_to_utf16");
  return moonbit_make_string(0, 0);
}
void jni_entry_exit(void *env) { (void)env; }
void jni_bind_app(void *env, void *context) {
  (void)env; (void)context;
}
void jni_bind_loader_from_object(void *env, void *owner) {
  (void)env; (void)owner;
}
void jni_stash_throwable_local(void *env, void *local_ex) {
  (void)env; (void)local_ex;
}

#endif
