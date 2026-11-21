/* Blocking-call completion. No JNI. Host tests link this file. */
#include <pthread.h>
#include <stdint.h>
#include <unistd.h>

#include "moonbit.h"

typedef struct {
  pthread_mutex_t mu;
  int ready;
  int wake_fd;
} jni_call_box_t;

static void jni_call_box_finalize(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  pthread_mutex_destroy(&box->mu);
}

MOONBIT_FFI_EXPORT
void *jni_call_box_new(void) {
  jni_call_box_t *box = (jni_call_box_t *)moonbit_make_external_object(
      jni_call_box_finalize, sizeof(jni_call_box_t));
  pthread_mutex_init(&box->mu, NULL);
  box->ready = 0;
  box->wake_fd = -1;
  return box;
}

MOONBIT_FFI_EXPORT
int32_t jni_call_box_is_ready(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  int ready;
  pthread_mutex_lock(&box->mu);
  ready = box->ready;
  pthread_mutex_unlock(&box->mu);
  return ready ? 1 : 0;
}

/* 0 = caller should wait. 1 = already complete. */
MOONBIT_FFI_EXPORT
int32_t jni_call_box_arm(void *p, int32_t fd) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  int ready;
  pthread_mutex_lock(&box->mu);
  ready = box->ready;
  if (!ready) {
    box->wake_fd = fd;
  }
  pthread_mutex_unlock(&box->mu);
  return ready ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void jni_call_box_disarm(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  pthread_mutex_lock(&box->mu);
  box->wake_fd = -1;
  pthread_mutex_unlock(&box->mu);
}

/* Safe from a non-MoonBit thread: only writes a pipe byte. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete(void *p) {
  jni_call_box_t *box = (jni_call_box_t *)p;
  int fd = -1;
  pthread_mutex_lock(&box->mu);
  box->ready = 1;
  fd = box->wake_fd;
  box->wake_fd = -1;
  pthread_mutex_unlock(&box->mu);
  if (fd >= 0) {
    char byte = 1;
    (void)write(fd, &byte, 1);
  }
}

static void *complete_soon_thread(void *p) {
  usleep(30 * 1000);
  jni_call_box_complete(p);
  return NULL;
}

/* Test helper. Not part of the MoonBit API. */
MOONBIT_FFI_EXPORT
void jni_call_box_complete_soon(void *p) {
  pthread_t thread;
  pthread_create(&thread, NULL, complete_soon_thread, p);
  pthread_detach(thread);
}
