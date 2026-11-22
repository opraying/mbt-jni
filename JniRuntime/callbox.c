/* Blocking-call completion. No JNI. Host tests link this file. */
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>

#include "moonbit.h"

typedef struct {
  _Atomic int32_t refs;
  pthread_mutex_t mu;
  int ready;
  int wake_fd;
} jni_cb_state_t;

typedef struct {
  jni_cb_state_t *st;
} jni_call_box_t;

static void state_retain(jni_cb_state_t *st) {
  atomic_fetch_add_explicit(&st->refs, 1, memory_order_relaxed);
}

static void state_release(jni_cb_state_t *st) {
  if (atomic_fetch_sub_explicit(&st->refs, 1, memory_order_acq_rel) == 1) {
    pthread_mutex_destroy(&st->mu);
    free(st);
  }
}

static void jni_call_box_finalize(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box->st != NULL) {
    state_release(box->st);
    box->st = NULL;
  }
}

MOONBIT_FFI_EXPORT
void *jni_call_box_new(void) {
  jni_call_box_t *box = (jni_call_box_t *)moonbit_make_external_object(
      jni_call_box_finalize, sizeof(jni_call_box_t));
  jni_cb_state_t *st = (jni_cb_state_t *)malloc(sizeof(jni_cb_state_t));
  atomic_init(&st->refs, 1);
  pthread_mutex_init(&st->mu, NULL);
  st->ready = 0;
  st->wake_fd = -1;
  box->st = st;
  return box;
}

MOONBIT_FFI_EXPORT
int32_t jni_call_box_is_ready(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st = box->st;
  int ready;
  pthread_mutex_lock(&st->mu);
  ready = st->ready;
  pthread_mutex_unlock(&st->mu);
  return ready ? 1 : 0;
}

/* 0 = caller should wait. 1 = already complete. */
MOONBIT_FFI_EXPORT
int32_t jni_call_box_arm(void *p, int32_t fd) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st = box->st;
  int ready;
  pthread_mutex_lock(&st->mu);
  ready = st->ready;
  if (!ready) {
    st->wake_fd = fd;
  }
  pthread_mutex_unlock(&st->mu);
  return ready ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void jni_call_box_disarm(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  jni_cb_state_t *st = box->st;
  pthread_mutex_lock(&st->mu);
  st->wake_fd = -1;
  pthread_mutex_unlock(&st->mu);
}

static void complete_state(jni_cb_state_t *st) {
  int fd = -1;
  pthread_mutex_lock(&st->mu);
  st->ready = 1;
  fd = st->wake_fd;
  st->wake_fd = -1;
  pthread_mutex_unlock(&st->mu);
  if (fd >= 0) {
    char byte = 1;
    (void)write(fd, &byte, 1);
  }
}

/* Safe from a non-MoonBit thread: only writes a pipe byte. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box != NULL && box->st != NULL) {
    complete_state(box->st);
  }
}

void *jni_call_box_retain_state(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  if (box == NULL || box->st == NULL) {
    return NULL;
  }
  state_retain(box->st);
  return box->st;
}

void jni_call_box_complete_state(void *raw_st) {
  jni_cb_state_t *st = (jni_cb_state_t *)raw_st;
  if (st != NULL) {
    complete_state(st);
    state_release(st);
  }
}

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