#ifndef JNI_COMMON_H
#define JNI_COMMON_H

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#include "moonbit.h"

/* Copy a MoonBit Bytes buffer into a NUL-terminated C string.
 * Trims a single trailing NUL if present (supporting both b"foo" and
 * b"foo\x00"), rejects NULL buffers, negative lengths, and embedded NULs.
 * Returns 1 on success (*out_ptr points to stack_buf or *out_heap), 0 on error. */
int jni_bytes_to_cstr(moonbit_bytes_t b, char *stack_buf, size_t stack_cap,
                      char **out_heap, const char **out_ptr);

static inline void jni_cstr_free(char *heap_buf) {
  if (heap_buf != NULL) {
    free(heap_buf);
  }
}

/* Enqueue blocking native resource teardown onto a dedicated detached worker
 * thread. Safe to call from MoonBit GC finalizers: never releases or acquires
 * the MoonBit GIL, never calls JNI, and never blocks on I/O or thread joins. */
void jni_async_dispose_enqueue(void (*fn)(void *), void *ctx);

/* Test helper: wait until all currently queued async dispose tasks complete. */
void jni_async_dispose_flush(void);

/* Shared GIL lifecycle hooks (Android real GIL + host test GIL). */
void jni_gil_source_inc(void);
void jni_gil_source_dec(void);
int32_t jni_gil_release(void);
int32_t jni_gil_leaf_release(void);
void jni_gil_restore(int32_t token);
void jni_gil_restore_ptr(int32_t *token);
int32_t jni_gil_hold(void);
void jni_gil_unhold(int32_t acquired);
void jni_gil_unhold_ptr(int32_t *acquired);
int64_t jni_gil_source_count(void);

/* MainOnly affinity (mbt-objc2 0.9.1 alignment), defined in callback.c.
 * jni_on_main_looper_thread: 1 if the calling thread owns the captured main
 * ALooper (always 0 on the host). jni_main_only_check: call from a MainOnly
 * callback that holds no GIL source; counts a violation (abort with
 * JNI_AFFINITY_ABORT=1) if it runs off the main looper thread while no GIL
 * source is live. */
int32_t jni_on_main_looper_thread(void);
void jni_main_only_check(const char *what);
int64_t jni_affinity_violations(void);

#endif
