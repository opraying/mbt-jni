#include <stdint.h>
#include <string.h>
#include <time.h>

#include "moonbit.h"

/*
 * Primitive array region copy.
 *
 * kind: 0 Z, 1 B, 2 C, 3 S, 4 I, 5 J, 6 F, 7 D.
 * A region whose byte size is >= 64KB uses Get/ReleasePrimitiveArrayCritical
 * and memcpy. Between those two calls this thread must not make another JNI
 * call, and it must not release the GIL: another thread entering JNI while a
 * critical array is pinned can stall the VM. The copy itself is the whole
 * critical section. Smaller regions use Get/Set*ArrayRegion.
 *
 * `store` is 0 for a get (Java -> buf) and 1 for a set (buf -> Java).
 * Returns 0 on success, -1 if the array or the env is missing.
 */

void jni_bytes_fill(uint8_t *buf, int32_t len, int32_t seed) {
  int32_t i;
  if (buf == NULL || len < 0) {
    return;
  }
  for (i = 0; i < len; i++) {
    buf[i] = (uint8_t)(seed + i);
  }
}

int32_t jni_bytes_check(uint8_t *buf, int32_t len, int32_t seed) {
  int32_t i;
  if (buf == NULL || len < 0) {
    return 0;
  }
  for (i = 0; i < len; i++) {
    if (buf[i] != (uint8_t)(seed + i)) {
      return 0;
    }
  }
  return 1;
}

int64_t jni_mono_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

#ifdef __ANDROID__

#include "runtime.h"

extern uint64_t jni_object_peer(void *external);

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

static int elem_size(int32_t kind) {
  switch (kind) {
  case 0:
  case 1:
    return 1;
  case 2:
  case 3:
    return 2;
  case 4:
  case 6:
    return 4;
  default:
    return 8;
  }
}

int32_t jni_array_length(void *array_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jarray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  return (int32_t)(*env)->GetArrayLength(env, arr);
}

void *jni_new_prim_array(int32_t kind, int32_t len) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr = NULL;
  if (env == NULL || len < 0) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    switch (kind) {
    case 0:
      arr = (*env)->NewBooleanArray(env, len);
      break;
    case 1:
      arr = (*env)->NewByteArray(env, len);
      break;
    case 2:
      arr = (*env)->NewCharArray(env, len);
      break;
    case 3:
      arr = (*env)->NewShortArray(env, len);
      break;
    case 4:
      arr = (*env)->NewIntArray(env, len);
      break;
    case 5:
      arr = (*env)->NewLongArray(env, len);
      break;
    case 6:
      arr = (*env)->NewFloatArray(env, len);
      break;
    default:
      arr = (*env)->NewDoubleArray(env, len);
      break;
    }
    if (jni_in_native() && (*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (arr != NULL) {
        (*env)->DeleteLocalRef(env, arr);
      }
      return NULL;
    }
  }
  return jni_promote(env, arr);
}

static void region_get(JNIEnv *env, jarray arr, int32_t kind, int32_t start,
                        void *buf, int32_t len) {
  switch (kind) {
  case 0:
    (*env)->GetBooleanArrayRegion(env, arr, start, len, (jboolean *)buf);
    break;
  case 1:
    (*env)->GetByteArrayRegion(env, arr, start, len, (jbyte *)buf);
    break;
  case 2:
    (*env)->GetCharArrayRegion(env, arr, start, len, (jchar *)buf);
    break;
  case 3:
    (*env)->GetShortArrayRegion(env, arr, start, len, (jshort *)buf);
    break;
  case 4:
    (*env)->GetIntArrayRegion(env, arr, start, len, (jint *)buf);
    break;
  case 5:
    (*env)->GetLongArrayRegion(env, arr, start, len, (jlong *)buf);
    break;
  case 6:
    (*env)->GetFloatArrayRegion(env, arr, start, len, (jfloat *)buf);
    break;
  default:
    (*env)->GetDoubleArrayRegion(env, arr, start, len, (jdouble *)buf);
    break;
  }
}

static void region_set(JNIEnv *env, jarray arr, int32_t kind, int32_t start,
                        const void *buf, int32_t len) {
  switch (kind) {
  case 0:
    (*env)->SetBooleanArrayRegion(env, arr, start, len, (const jboolean *)buf);
    break;
  case 1:
    (*env)->SetByteArrayRegion(env, arr, start, len, (const jbyte *)buf);
    break;
  case 2:
    (*env)->SetCharArrayRegion(env, arr, start, len, (const jchar *)buf);
    break;
  case 3:
    (*env)->SetShortArrayRegion(env, arr, start, len, (const jshort *)buf);
    break;
  case 4:
    (*env)->SetIntArrayRegion(env, arr, start, len, (const jint *)buf);
    break;
  case 5:
    (*env)->SetLongArrayRegion(env, arr, start, len, (const jlong *)buf);
    break;
  case 6:
    (*env)->SetFloatArrayRegion(env, arr, start, len, (const jfloat *)buf);
    break;
  default:
    (*env)->SetDoubleArrayRegion(env, arr, start, len, (const jdouble *)buf);
    break;
  }
}

int32_t jni_array_region(void *array_obj, int32_t kind, int32_t start,
                         void *buf, int32_t len, int32_t store) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr;
  int64_t bytes;
  if (env == NULL || buf == NULL || len < 0 || start < 0) {
    return -1;
  }
  arr = (jarray)peer(array_obj);
  if (arr == NULL) {
    return -1;
  }
  bytes = (int64_t)len * (int64_t)elem_size(kind);
  /* The critical path memcpys without JNI's bounds check. An out-of-range
   * region takes the Get/Set<Type>ArrayRegion path below, which throws
   * ArrayIndexOutOfBoundsException instead of corrupting memory. */
  if (bytes >= 65536 &&
      (int64_t)start + (int64_t)len <= (int64_t)(*env)->GetArrayLength(env, arr)) {
    void *pinned;
    /* Critical: no JNI, no GIL release, until Release. */
    pinned = (*env)->GetPrimitiveArrayCritical(env, arr, NULL);
    if (pinned == NULL) {
      jni_capture_exception(env);
      return -1;
    }
    if (store) {
      memcpy((char *)pinned + (int64_t)start * elem_size(kind), buf,
             (size_t)bytes);
      (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, 0);
    } else {
      memcpy(buf, (char *)pinned + (int64_t)start * elem_size(kind),
             (size_t)bytes);
      (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, JNI_ABORT);
    }
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (store) {
      region_set(env, arr, kind, start, buf, len);
    } else {
      region_get(env, arr, kind, start, buf, len);
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  return 0;
}

void *jni_new_object_array(void *cls, int32_t len, void *init_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject arr;
  if (env == NULL || len < 0) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    arr = (*env)->NewObjectArray(env, len, (jclass)peer(cls), peer(init_obj));
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (arr != NULL) {
        (*env)->DeleteLocalRef(env, arr);
      }
      return NULL;
    }
  }
  return jni_promote(env, arr);
}

void *jni_object_array_get(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject elem;
  if (env == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    elem = (*env)->GetObjectArrayElement(env, (jobjectArray)peer(array_obj), index);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (elem != NULL) {
        (*env)->DeleteLocalRef(env, elem);
      }
      return NULL;
    }
  }
  if (elem == NULL) {
    return NULL;
  }
  return jni_promote(env, elem);
}

void jni_object_array_set(void *array_obj, int32_t index, void *value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  if (env == NULL) {
    return;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetObjectArrayElement(env, (jobjectArray)peer(array_obj), index,
                                  peer(value));
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
    }
  }
}

#else

int32_t jni_array_length(void *array_obj) {
  (void)array_obj;
  return 0;
}

void *jni_new_prim_array(int32_t kind, int32_t len) {
  (void)kind;
  (void)len;
  return NULL;
}

int32_t jni_array_region(void *array_obj, int32_t kind, int32_t start,
                         void *buf, int32_t len, int32_t store) {
  (void)array_obj;
  (void)kind;
  (void)start;
  (void)buf;
  (void)len;
  (void)store;
  return -1;
}

void *jni_new_object_array(void *cls, int32_t len, void *init_obj) {
  (void)cls;
  (void)len;
  (void)init_obj;
  return NULL;
}

void *jni_object_array_get(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return NULL;
}

void jni_object_array_set(void *array_obj, int32_t index, void *value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

#endif

int32_t jni_array_region_bytes(void *array_obj, int32_t kind, int32_t start,
                               uint8_t *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_i32(void *array_obj, int32_t kind, int32_t start,
                             int32_t *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_i64(void *array_obj, int32_t kind, int32_t start,
                             int64_t *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_f32(void *array_obj, int32_t kind, int32_t start,
                             float *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_f64(void *array_obj, int32_t kind, int32_t start,
                             double *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_u16(void *array_obj, int32_t kind, int32_t start,
                             uint16_t *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_i16(void *array_obj, int32_t kind, int32_t start,
                             int16_t *buf, int32_t len, int32_t store) {
  return jni_array_region(array_obj, kind, start, buf, len, store);
}
