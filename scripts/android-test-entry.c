#include <android/log.h>
#include <jni.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "moonbit.h"
#include "runtime.h"

extern int main(int argc, char **argv);

static void gil_probe_finalize(void *ignored) { (void)ignored; }

extern void jni_mark_runtime_ready(void);
extern void jni_call_box_complete(void *box);
extern void jni_fire_from_foreign(void);

JNIEXPORT void JNICALL
Java_research_mbt_testharness_Probe_nativeComplete(JNIEnv *env, jclass cls,
                                                   jlong box) {
  (void)env;
  (void)cls;
  jni_call_box_complete((void *)(intptr_t)box);
}

JNIEXPORT void JNICALL
Java_research_mbt_testharness_Probe_nativePostFromThread(JNIEnv *env, jclass cls) {
  (void)cls;
  jni_env_enter(env);
  jni_fire_from_foreign();
  jni_entry_exit(env);
}

static void *pump(void *arg) {
  FILE *fp = fdopen((int)(intptr_t)arg, "r");
  char line[1024];
  if (fp == NULL) {
    return NULL;
  }
  while (fgets(line, sizeof(line), fp) != NULL) {
    size_t n = strlen(line);
    if (n > 0 && line[n - 1] == '\n') {
      line[n - 1] = '\0';
    }
    __android_log_print(ANDROID_LOG_INFO, "jni-test", "%s", line);
  }
  fclose(fp);
  return NULL;
}

JNIEXPORT jint JNICALL
Java_research_mbt_testharness_MainActivity_runTests(JNIEnv *env, jobject thiz,
                                                    jstring spec) {
  const char *spec_utf = NULL;
  char *argv[3];
  int argc = 1;
  int rc;
  int pipes[2];
  pthread_t thr;
  int pumped = 0;
  setenv("JNI_ABORT_ON_RT_GIL", "1", 0);
  jni_env_enter(env);
  jni_bind_app(env, thiz);
  jni_mark_runtime_ready();
  if (spec != NULL) {
    spec_utf = (*env)->GetStringUTFChars(env, spec, NULL);
  }
  argv[0] = "mbt-test";
  if (spec_utf != NULL && spec_utf[0] != '\0') {
    argv[1] = (char *)spec_utf;
    argv[2] = NULL;
    argc = 2;
  } else {
    argv[1] = NULL;
  }
  if (pipe(pipes) == 0) {
    dup2(pipes[1], STDOUT_FILENO);
    dup2(pipes[1], STDERR_FILENO);
    close(pipes[1]);
    setvbuf(stdout, NULL, _IOLBF, 0);
    setvbuf(stderr, NULL, _IOLBF, 0);
    if (pthread_create(&thr, NULL, pump, (void *)(intptr_t)pipes[0]) == 0) {
      pumped = 1;
    }
  }
  {
    int32_t gil = jni_gil_hold();
    rc = main(argc, argv);
    jni_gil_unhold(gil);
  }
  fflush(stdout);
  fflush(stderr);
  if (pumped) {
    close(STDOUT_FILENO);
    close(STDERR_FILENO);
    pthread_join(thr, NULL);
  }
  if (spec_utf != NULL) {
    (*env)->ReleaseStringUTFChars(env, spec, spec_utf);
  }
  jni_entry_exit(env);
  __android_log_print(ANDROID_LOG_INFO, "jni-test", "exit=%d", rc);
  return rc;
}

JNIEXPORT jint JNICALL
Java_research_mbt_testharness_Probe_nativeTouch(JNIEnv *env, jclass cls) {
  (void)cls;
  jni_env_enter(env);
  {
    JNI_GIL_HOLD_SCOPE;
    /* MoonBit's RC heap. Deadlocks if the caller still holds the GIL. */
    (void)moonbit_make_external_object(gil_probe_finalize, sizeof(void *));
  }
  jni_entry_exit(env);
  return 7;
}
