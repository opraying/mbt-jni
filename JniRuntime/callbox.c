/* Blocking-call completion. No JNI. Host tests link this file. */
#ifdef _WIN32
#include <windows.h>
#else
#include <fcntl.h>
#include <pthread.h>
#include <unistd.h>
#endif
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>

#include "moonbit.h"

#ifdef _WIN32
typedef struct {
  _Atomic int32_t refs;
  CRITICAL_SECTION mu;
  int ready;
  uint64_t wake_fd;
  int has_wake;
} jni_cb_state_t;
#else
typedef struct {
  _Atomic int32_t refs;
  pthread_mutex_t mu;
  int ready;
  int wake_fd;
} jni_cb_state_t;
#endif

typedef struct {
  jni_cb_state_t *st;
} jni_call_box_t;

static void cb_lock(jni_cb_state_t *st) {
#ifdef _WIN32
  EnterCriticalSection(&st->mu);
#else
  pthread_mutex_lock(&st->mu);
#endif
}

static void cb_unlock(jni_cb_state_t *st) {
#ifdef _WIN32
  LeaveCriticalSection(&st->mu);
#else
  pthread_mutex_unlock(&st->mu);
#endif
}

static int state_try_retain(jni_cb_state_t *st) {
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

static void state_release(jni_cb_state_t *st) {
  if (atomic_fetch_sub_explicit(&st->refs, 1, memory_order_acq_rel) == 1) {
#ifdef _WIN32
    DeleteCriticalSection(&st->mu);
#else
    pthread_mutex_destroy(&st->mu);
#endif
    free(st);
  }
}

static void jni_call_box_finalize(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box != NULL && box->st != NULL) {
    state_release(box->st);
    box->st = NULL;
  }
}

MOONBIT_FFI_EXPORT
void *jni_call_box_new(void) {
  jni_call_box_t *box = (jni_call_box_t *)moonbit_make_external_object(
      jni_call_box_finalize, sizeof(jni_call_box_t));
  jni_cb_state_t *st = (jni_cb_state_t *)malloc(sizeof(jni_cb_state_t));
  box->st = NULL;
  if (st == NULL) {
    return box;
  }
  atomic_init(&st->refs, 1);
#ifdef _WIN32
  InitializeCriticalSection(&st->mu);
  st->wake_fd = 0;
  st->has_wake = 0;
#else
  pthread_mutex_init(&st->mu, NULL);
  st->wake_fd = -1;
#endif
  st->ready = 0;
  box->st = st;
  return box;
}

MOONBIT_FFI_EXPORT
int32_t jni_call_box_is_ready(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st;
  int ready;
  if (box == NULL || box->st == NULL) {
    return 1;
  }
  st = box->st;
  cb_lock(st);
  ready = st->ready;
  cb_unlock(st);
  return ready ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t jni_call_box_pipe_open(uint64_t *fds) {
  if (fds == NULL || (int32_t)Moonbit_array_length(fds) < 2) {
    return -1;
  }
#ifdef _WIN32
  HANDLE rh = NULL;
  HANDLE wh = NULL;
  if (!CreatePipe(&rh, &wh, NULL, 0)) {
    return -1;
  }
  fds[0] = (uint64_t)(uintptr_t)rh;
  fds[1] = (uint64_t)(uintptr_t)wh;
  return 0;
#else
  int raw[2] = {-1, -1};
  int fl;
  if (pipe(raw) != 0) {
    return -1;
  }
  fl = fcntl(raw[0], F_GETFD);
  if (fl >= 0) (void)fcntl(raw[0], F_SETFD, fl | FD_CLOEXEC);
  fl = fcntl(raw[1], F_GETFD);
  if (fl >= 0) (void)fcntl(raw[1], F_SETFD, fl | FD_CLOEXEC);
  fl = fcntl(raw[0], F_GETFL);
  if (fl >= 0) (void)fcntl(raw[0], F_SETFL, fl | O_NONBLOCK);
  fl = fcntl(raw[1], F_GETFL);
  if (fl >= 0) (void)fcntl(raw[1], F_SETFL, fl | O_NONBLOCK);
  fds[0] = (uint64_t)(int64_t)raw[0];
  fds[1] = (uint64_t)(int64_t)raw[1];
  return 0;
#endif
}

MOONBIT_FFI_EXPORT
void jni_call_box_pipe_close(uint64_t fd) {
#ifdef _WIN32
  if (fd != 0) {
    CloseHandle((HANDLE)(uintptr_t)fd);
  }
#else
  close((int32_t)fd);
#endif
}

#ifdef _WIN32
MOONBIT_FFI_EXPORT
void *jni_call_box_fd_from_bits(uint64_t bits) {
  return (void *)(uintptr_t)bits;
}
#else
MOONBIT_FFI_EXPORT
int32_t jni_call_box_fd_from_bits(uint64_t bits) {
  return (int32_t)bits;
}
#endif

/* 0 = caller should wait. 1 = already complete. */
MOONBIT_FFI_EXPORT
int32_t jni_call_box_arm(void *p, uint64_t fd) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st;
  int ready;
  if (box == NULL || box->st == NULL) {
    return 1;
  }
  st = box->st;
  cb_lock(st);
  ready = st->ready;
  if (!ready) {
#ifdef _WIN32
    st->wake_fd = fd;
    st->has_wake = 1;
#else
    st->wake_fd = (int32_t)fd;
#endif
  }
  cb_unlock(st);
  return ready ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void jni_call_box_disarm(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st;
  if (box == NULL || box->st == NULL) {
    return;
  }
  st = box->st;
  cb_lock(st);
#ifdef _WIN32
  st->wake_fd = 0;
  st->has_wake = 0;
#else
  st->wake_fd = -1;
#endif
  cb_unlock(st);
}

static void complete_state(jni_cb_state_t *st) {
  cb_lock(st);
  st->ready = 1;
#ifdef _WIN32
  if (st->has_wake) {
    uint8_t byte = 1;
    DWORD written = 0;
    HANDLE h = (HANDLE)(uintptr_t)st->wake_fd;
    st->wake_fd = 0;
    st->has_wake = 0;
    (void)WriteFile(h, &byte, 1, &written, NULL);
  }
#else
  if (st->wake_fd >= 0) {
    int fd = st->wake_fd;
    char byte = 1;
    st->wake_fd = -1;
    (void)write(fd, &byte, 1);
  }
#endif
  cb_unlock(st);
}

/* Same-thread / caller-pinned complete. For cross-thread foreign completion,
 * use jni_call_box_retain_raw + jni_call_box_complete_raw + jni_call_box_release_raw. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box != NULL && box->st != NULL) {
    jni_cb_state_t *st = box->st;
    if (state_try_retain(st)) {
      complete_state(st);
      state_release(st);
    }
  }
}

void *jni_call_box_retain_state(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box == NULL || box->st == NULL) {
    return NULL;
  }
  if (!state_try_retain(box->st)) {
    return NULL;
  }
  return box->st;
}

void jni_call_box_complete_state(void *raw_st) {
  jni_cb_state_t *st = (jni_cb_state_t *)raw_st;
  if (st != NULL) {
    complete_state(st);
    state_release(st);
  }
}

/* Cross-thread foreign handle API: owns a refcounted malloc state independent
 * of the MoonBit GC CallBox wrapper. */
MOONBIT_FFI_EXPORT
uint64_t jni_call_box_retain_raw(void *p) {
  void *st = jni_call_box_retain_state(p);
  return (uint64_t)(uintptr_t)st;
}

MOONBIT_FFI_EXPORT
void jni_call_box_complete_raw(uint64_t raw) {
  if (raw != 0) {
    complete_state((jni_cb_state_t *)(uintptr_t)raw);
  }
}

MOONBIT_FFI_EXPORT
void jni_call_box_release_raw(uint64_t raw) {
  if (raw != 0) {
    state_release((jni_cb_state_t *)(uintptr_t)raw);
  }
}

#ifdef _WIN32
static DWORD WINAPI complete_soon_thread(LPVOID raw_st) {
  Sleep(30);
  jni_call_box_complete_state(raw_st);
  return 0;
}

/* Test helper. Not part of the MoonBit API. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete_soon(void *p) {
  void *st = jni_call_box_retain_state(p);
  HANDLE h;
  if (st == NULL) {
    return;
  }
  h = CreateThread(NULL, 0, complete_soon_thread, st, 0, NULL);
  if (h != NULL) {
    CloseHandle(h);
  } else {
    state_release((jni_cb_state_t *)st);
  }
}
#else
static void *complete_soon_thread(void *raw_st) {
  usleep(30 * 1000);
  jni_call_box_complete_state(raw_st);
  return NULL;
}

/* Test helper. Not part of the MoonBit API. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete_soon(void *p) {
  void *st = jni_call_box_retain_state(p);
  pthread_t thread;
  if (st == NULL) {
    return;
  }
  if (pthread_create(&thread, NULL, complete_soon_thread, st) == 0) {
    pthread_detach(thread);
  } else {
    state_release((jni_cb_state_t *)st);
  }
}

typedef struct {
  uint64_t raw;
  int32_t iters;
} jni_cb_race_arg_t;

static void *cb_race_worker(void *arg) {
  jni_cb_race_arg_t *a = (jni_cb_race_arg_t *)arg;
  int32_t i;
  for (i = 0; i < a->iters; i++) {
    jni_call_box_complete_raw(a->raw);
  }
  jni_call_box_release_raw(a->raw);
  free(a);
  return NULL;
}

MOONBIT_FFI_EXPORT
int32_t jni_test_callbox_race(void *box_obj, int32_t iters) {
  uint64_t raw = jni_call_box_retain_raw(box_obj);
  jni_cb_race_arg_t *arg;
  pthread_t thr;
  int32_t i;
  if (raw == 0 || iters <= 0) {
    jni_call_box_release_raw(raw);
    return 0;
  }
  arg = (jni_cb_race_arg_t *)malloc(sizeof(jni_cb_race_arg_t));
  if (arg == NULL) {
    jni_call_box_release_raw(raw);
    return 0;
  }
  arg->raw = raw;
  arg->iters = iters;
  if (pthread_create(&thr, NULL, cb_race_worker, arg) != 0) {
    jni_call_box_release_raw(raw);
    free(arg);
    return 0;
  }
  for (i = 0; i < iters; i++) {
    jni_call_box_complete(box_obj);
    (void)jni_call_box_is_ready(box_obj);
  }
  pthread_join(thr, NULL);
  return jni_call_box_is_ready(box_obj) ? 1 : 0;
}
#endif