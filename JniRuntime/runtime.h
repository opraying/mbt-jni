#ifndef JNI_RUNTIME_H
#define JNI_RUNTIME_H

#include <jni.h>
#include <stdint.h>
#include "jni_common.h"

/* Remember the VM. Call once from the Java entry, before promote/init. */
void jni_bind_vm(JNIEnv *env);

/* Bind JNIEnv for this thread. MoonBit calls use it; they do not take env. */
void jni_env_enter(JNIEnv *env);
void jni_env_leave(void);

/* Capture the app ClassLoader from an Activity or Application. */
void jni_bind_app(JNIEnv *env, jobject context);

/* Capture the app ClassLoader from any Context or arbitrary app-loaded object. */
void jni_bind_loader_from_object(JNIEnv *env, jobject owner);

/* Idempotent cold-start bootstrap from any Java entry (Application/stub adopt). */
void jni_bootstrap_from_java(JNIEnv *env, jobject owner);

/* Stash a local jthrowable as the current call's pending JNI exception. */
void jni_stash_throwable_local(JNIEnv *env, jthrowable local_ex);

/* Rethrow a stashed unchecked exception into Java, then clear the thread env. */
void jni_entry_exit(JNIEnv *env);

/* Local ref -> MoonBit JObject (global ref + external object). */
void *jni_promote(JNIEnv *env, jobject local);

/* MoonBit's RC is single-threaded. Entries hold the lock when foreign sources
 * exist (Scoped GIL); Java calls release it. Pure leaf JNI ops skip release
 * unless another thread is waiting. */
void jni_gil_enter(void);
void jni_gil_exit(void);
void jni_gil_source_inc(void);
void jni_gil_source_dec(void);
int32_t jni_gil_release(void);
int32_t jni_gil_leaf_release(void);
void jni_gil_restore(int32_t token);
void jni_gil_restore_ptr(int32_t *token);
int32_t jni_gil_hold(void);
void jni_gil_unhold(int32_t acquired);
void jni_gil_unhold_ptr(int32_t *acquired);
int32_t jni_is_realtime_thread(void);

#define JNI_GIL_RELEASE_SCOPE                                                  \
  int32_t jni_gil_tok_ __attribute__((cleanup(jni_gil_restore_ptr), unused)) = \
      jni_gil_release()
#define JNI_GIL_LEAF_SCOPE                                                     \
  int32_t jni_gil_tok_ __attribute__((cleanup(jni_gil_restore_ptr), unused)) = \
      jni_gil_leaf_release()
#define JNI_GIL_HOLD_SCOPE                                                     \
  int32_t jni_gil_acq_ __attribute__((cleanup(jni_gil_unhold_ptr), unused)) =  \
      jni_gil_hold()

void jni_leave_native(void);
void jni_capture_exception(void *env);
void *jni_current_env(void);
void *jni_ensure_env(void);
/* Non-attaching env lookup for GC finalizers (never calls AttachCurrentThread). */
JNIEnv *jni_try_env_attached(void);
/* Queue a GlobalRef/WeakGlobalRef for deletion when a finalizer runs detached. */
void jni_defer_delete_ref(jobject ref, int is_weak);
/* Drain deferred ref deletions on an attached thread at a safe JNI boundary. */
void jni_drain_deferred_refs(JNIEnv *env);
int32_t jni_in_native(void);
void *jni_app_loader(void);
/* One class lookup for every C file; see runtime.c. Local ref or NULL. */
jclass jni_find_class_any(JNIEnv *env, const char *slash);
jclass jni_find_app_class(JNIEnv *env, const char *slash);
int32_t jni_live_globals(void);
void jni_register_natives(JavaVM *vm);
void jni_write_crash_bytes(const char *data, int32_t len);

#endif
