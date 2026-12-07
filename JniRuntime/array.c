#include <stdint.h>
#include <stdlib.h>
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
  if (buf == NULL || len < 0 || len > (int32_t)Moonbit_array_length(buf)) {
    return;
  }
  for (i = 0; i < len; i++) {
    buf[i] = (uint8_t)(seed + i);
  }
}

int32_t jni_bytes_check(uint8_t *buf, int32_t len, int32_t seed) {
  int32_t i;
  if (buf == NULL || len < 0 || len > (int32_t)Moonbit_array_length(buf)) {
    return 0;
  }
  for (i = 0; i < len; i++) {
    if (buf[i] != (uint8_t)(seed + i)) {
      return 0;
    }
  }
  return 1;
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
  case 5:
  case 7:
    return 8;
  default:
    return 0;
  }
}

int64_t jni_mono_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

void jni_ffi_nop(void) {}

#ifdef __ANDROID__

#include <android/log.h>

#include "runtime.h"

extern uint64_t jni_object_peer(void *external);

static void array_index_oob_abort(int32_t index, int32_t len) {
  __android_log_print(ANDROID_LOG_ERROR, "jni-mbt",
                      "Java array index out of bounds: index %d, length %d",
                      index, len);
  abort();
}

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

int32_t jni_array_length(void *array_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr;
  int32_t n;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jarray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  n = (int32_t)(*env)->GetArrayLength(env, arr);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return 0;
  }
  return n;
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
  int esz;
  int64_t bytes;
  uint64_t start_bytes;
  if (env == NULL || buf == NULL || len < 0 || start < 0) {
    return -1;
  }
  esz = elem_size(kind);
  if (esz == 0) {
    return -1;
  }
  arr = (jarray)peer(array_obj);
  if (arr == NULL) {
    return -1;
  }
  bytes = (int64_t)len * (int64_t)esz;
  start_bytes = (uint64_t)(uint32_t)start * (uint64_t)(uint32_t)esz;
  /* The critical path memcpys without JNI's bounds check. An out-of-range
   * region takes the Get/Set<Type>ArrayRegion path below, which throws
   * ArrayIndexOutOfBoundsException instead of corrupting memory. */
  if (bytes >= 65536 && (uint64_t)bytes <= (uint64_t)SIZE_MAX &&
      start_bytes <= (uint64_t)SIZE_MAX) {
    jsize arr_len = (*env)->GetArrayLength(env, arr);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
    if ((int64_t)start + (int64_t)len <= (int64_t)arr_len) {
      void *pinned;
      /* Critical: no JNI, no GIL release, until Release. */
      pinned = (*env)->GetPrimitiveArrayCritical(env, arr, NULL);
      if (pinned == NULL) {
        jni_capture_exception(env);
        return -1;
      }
      if (store) {
        memcpy((char *)pinned + (size_t)start_bytes, buf, (size_t)bytes);
        (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, 0);
      } else {
        memcpy(buf, (char *)pinned + (size_t)start_bytes, (size_t)bytes);
        (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, JNI_ABORT);
      }
      return 0;
    }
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

int32_t jni_byte_array_get_one(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jbyteArray arr;
  jbyte value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jbyteArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetByteArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (int32_t)(uint8_t)value;
}

void jni_byte_array_set_one(void *array_obj, int32_t index, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jbyteArray arr;
  jbyte b = (jbyte)(uint8_t)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jbyteArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetByteArrayRegion(env, arr, (jsize)index, 1, &b);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

int32_t jni_prim_array_get_one_bool(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jbooleanArray arr;
  jboolean value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jbooleanArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetBooleanArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return value != 0 ? 1 : 0;
}

void jni_prim_array_set_one_bool(void *array_obj, int32_t index,
                                 int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jbooleanArray arr;
  jboolean v = value != 0 ? JNI_TRUE : JNI_FALSE;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jbooleanArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetBooleanArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

int32_t jni_prim_array_get_one_char(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jcharArray arr;
  jchar value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jcharArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetCharArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (int32_t)(uint16_t)value;
}

void jni_prim_array_set_one_char(void *array_obj, int32_t index,
                                 int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jcharArray arr;
  jchar v = (jchar)(uint16_t)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jcharArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetCharArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

int32_t jni_prim_array_get_one_short(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jshortArray arr;
  jshort value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jshortArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetShortArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (int32_t)(int16_t)value;
}

void jni_prim_array_set_one_short(void *array_obj, int32_t index,
                                  int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jshortArray arr;
  jshort v = (jshort)(int16_t)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jshortArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetShortArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

int32_t jni_prim_array_get_one_int(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jintArray arr;
  jint value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jintArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetIntArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (int32_t)value;
}

void jni_prim_array_set_one_int(void *array_obj, int32_t index, int32_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jintArray arr;
  jint v = (jint)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jintArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetIntArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

int64_t jni_prim_array_get_one_long(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jlongArray arr;
  jlong value = 0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0;
  }
  arr = (jlongArray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetLongArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (int64_t)value;
}

void jni_prim_array_set_one_long(void *array_obj, int32_t index,
                                 int64_t value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jlongArray arr;
  jlong v = (jlong)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jlongArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetLongArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

float jni_prim_array_get_one_float(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jfloatArray arr;
  jfloat value = 0.0f;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0.0f;
  }
  arr = (jfloatArray)peer(array_obj);
  if (arr == NULL) {
    return 0.0f;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetFloatArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (float)value;
}

void jni_prim_array_set_one_float(void *array_obj, int32_t index, float value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jfloatArray arr;
  jfloat v = (jfloat)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jfloatArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetFloatArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
}

double jni_prim_array_get_one_double(void *array_obj, int32_t index) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jdoubleArray arr;
  jdouble value = 0.0;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return 0.0;
  }
  arr = (jdoubleArray)peer(array_obj);
  if (arr == NULL) {
    return 0.0;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetDoubleArrayRegion(env, arr, (jsize)index, 1, &value);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  return (double)value;
}

void jni_prim_array_set_one_double(void *array_obj, int32_t index,
                                   double value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jdoubleArray arr;
  jdouble v = (jdouble)value;
  int oob = 0;
  if (env == NULL || array_obj == NULL) {
    return;
  }
  arr = (jdoubleArray)peer(array_obj);
  if (arr == NULL) {
    return;
  }
  if (index < 0) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->SetDoubleArrayRegion(env, arr, (jsize)index, 1, &v);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      oob = 1;
    }
  }
  if (oob) {
    array_index_oob_abort(index, (int32_t)(*env)->GetArrayLength(env, arr));
  }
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

extern int32_t jni_track_native(JNIEnv *env, jobject owner, void *ptr);

void *jni_new_direct_byte_buffer(uint64_t addr, int64_t capacity) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject buf;
  if (env == NULL || addr == 0 || capacity < 0 ||
      (uint64_t)capacity > (uint64_t)SIZE_MAX) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    buf = (*env)->NewDirectByteBuffer(env, (void *)(uintptr_t)addr,
                                      (jlong)capacity);
    if ((*env)->ExceptionCheck(env) || buf == NULL) {
      jni_capture_exception(env);
      if (buf != NULL) {
        (*env)->DeleteLocalRef(env, buf);
      }
      return NULL;
    }
  }
  return jni_promote(env, buf);
}

void *jni_alloc_direct_buffer(int64_t capacity) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  void *ptr;
  jobject buf;
  if (env == NULL || capacity < 0 || (uint64_t)capacity > (uint64_t)SIZE_MAX) {
    return NULL;
  }
  ptr = calloc(capacity > 0 ? (size_t)capacity : 1, 1);
  if (ptr == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    buf = (*env)->NewDirectByteBuffer(env, ptr, (jlong)capacity);
    if ((*env)->ExceptionCheck(env) || buf == NULL) {
      jni_capture_exception(env);
      if (buf != NULL) {
        (*env)->DeleteLocalRef(env, buf);
      }
      free(ptr);
      return NULL;
    }
  }
  if (!jni_track_native(env, buf, ptr)) {
    (*env)->DeleteLocalRef(env, buf);
    free(ptr);
    return NULL;
  }
  return jni_promote(env, buf);
}

uint64_t jni_direct_buffer_address(void *buf_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject buf;
  void *addr;
  if (env == NULL || buf_obj == NULL) {
    return 0;
  }
  buf = peer(buf_obj);
  if (buf == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    addr = (*env)->GetDirectBufferAddress(env, buf);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return (uint64_t)(uintptr_t)addr;
}

int64_t jni_direct_buffer_capacity(void *buf_obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject buf;
  jlong cap;
  if (env == NULL || buf_obj == NULL) {
    return -1;
  }
  buf = peer(buf_obj);
  if (buf == NULL) {
    return -1;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    cap = (*env)->GetDirectBufferCapacity(env, buf);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  return (int64_t)cap;
}

static int32_t direct_buffer_copy_impl(void *buf_obj, int64_t offset,
                                       uint8_t *bytes, int32_t bytes_start,
                                       int32_t len, int32_t store) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject buf;
  uint8_t *addr;
  jlong cap;
  int32_t blen;
  if (env == NULL || buf_obj == NULL || bytes == NULL || offset < 0 ||
      bytes_start < 0 || len < 0) {
    return -1;
  }
  if ((uint64_t)offset > (uint64_t)SIZE_MAX ||
      (uint64_t)len > (uint64_t)SIZE_MAX ||
      (uint64_t)offset > (uint64_t)SIZE_MAX - (uint64_t)len) {
    return -1;
  }
  blen = (int32_t)Moonbit_array_length(bytes);
  if (bytes_start > blen || len > blen - bytes_start) {
    return -1;
  }
  buf = peer(buf_obj);
  if (buf == NULL) {
    return -1;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    addr = (uint8_t *)(*env)->GetDirectBufferAddress(env, buf);
    cap = addr == NULL ? -1 : (*env)->GetDirectBufferCapacity(env, buf);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  if (addr == NULL || cap < 0 || offset > (int64_t)cap ||
      (int64_t)len > (int64_t)cap - offset) {
    return -1;
  }
  if (len > 0) {
    if (store) {
      memcpy(addr + (size_t)offset, bytes + (size_t)bytes_start, (size_t)len);
    } else {
      memcpy(bytes + (size_t)bytes_start, addr + (size_t)offset, (size_t)len);
    }
  }
  return 0;
}

int32_t jni_direct_buffer_copy_bytes(void *buf_obj, int64_t offset,
                                     uint8_t *bytes, int32_t bytes_start,
                                     int32_t len, int32_t store) {
  return direct_buffer_copy_impl(buf_obj, offset, bytes, bytes_start, len,
                                 store);
}

int32_t jni_direct_buffer_copy_u8(void *buf_obj, int64_t offset,
                                  uint8_t *bytes, int32_t bytes_start,
                                  int32_t len, int32_t store) {
  return direct_buffer_copy_impl(buf_obj, offset, bytes, bytes_start, len,
                                 store);
}

moonbit_bytes_t jni_direct_buffer_read_new(void *buf_obj, int64_t offset,
                                           int32_t len, int32_t *out_ok) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject buf;
  uint8_t *addr;
  jlong cap;
  moonbit_bytes_t out;
  if (out_ok != NULL && (int32_t)Moonbit_array_length(out_ok) >= 1) {
    out_ok[0] = 0;
  }
  if (env == NULL || buf_obj == NULL || offset < 0 || len < 0 ||
      (uint64_t)offset > (uint64_t)SIZE_MAX ||
      (uint64_t)len > (uint64_t)SIZE_MAX ||
      (uint64_t)offset > (uint64_t)SIZE_MAX - (uint64_t)len) {
    return moonbit_make_bytes(0, 0);
  }
  buf = peer(buf_obj);
  if (buf == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  {
    JNI_GIL_LEAF_SCOPE;
    addr = (uint8_t *)(*env)->GetDirectBufferAddress(env, buf);
    cap = addr == NULL ? -1 : (*env)->GetDirectBufferCapacity(env, buf);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      addr = NULL;
      cap = -1;
    }
  }
  if (addr == NULL || cap < 0 || offset > (int64_t)cap ||
      (int64_t)len > (int64_t)cap - offset) {
    return moonbit_make_bytes(0, 0);
  }
  out = moonbit_make_bytes(len, 0);
  if (len > 0) {
    memcpy(out, addr + (size_t)offset, (size_t)len);
  }
  if (out_ok != NULL && (int32_t)Moonbit_array_length(out_ok) >= 1) {
    out_ok[0] = 1;
  }
  return out;
}

int32_t jni_prim_array_blit_direct_buffer(void *array_obj, int32_t kind,
                                          int32_t arr_offset, void *buf_obj,
                                          int32_t buf_byte_offset,
                                          int32_t elem_count, int32_t to_buf) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr;
  jobject buf;
  int32_t arr_len;
  uint8_t *buf_addr;
  jlong buf_cap;
  int32_t esz;
  int64_t byte_len;
  uint64_t arr_byte_off;
  void *pinned;
  uint8_t *arr_ptr;
  if (env == NULL || array_obj == NULL || buf_obj == NULL || arr_offset < 0 ||
      buf_byte_offset < 0 || elem_count < 0) {
    return 0;
  }
  esz = elem_size(kind);
  if (esz == 0) {
    return 0;
  }
  arr = (jarray)peer(array_obj);
  buf = peer(buf_obj);
  if (arr == NULL || buf == NULL) {
    return 0;
  }
  byte_len = (int64_t)elem_count * (int64_t)esz;
  arr_byte_off = (uint64_t)(uint32_t)arr_offset * (uint64_t)(uint32_t)esz;
  if ((uint64_t)byte_len > (uint64_t)SIZE_MAX ||
      arr_byte_off > (uint64_t)SIZE_MAX ||
      (uint64_t)(uint32_t)buf_byte_offset > (uint64_t)SIZE_MAX) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    arr_len = (int32_t)(*env)->GetArrayLength(env, arr);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
    buf_addr = (uint8_t *)(*env)->GetDirectBufferAddress(env, buf);
    buf_cap =
        buf_addr == NULL ? -1 : (*env)->GetDirectBufferCapacity(env, buf);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  if (buf_addr == NULL || buf_cap < 0) {
    return 0;
  }
  if ((int64_t)arr_offset > (int64_t)arr_len ||
      (int64_t)elem_count > (int64_t)arr_len - (int64_t)arr_offset) {
    return 0;
  }
  if ((int64_t)buf_byte_offset > (int64_t)buf_cap ||
      byte_len > (int64_t)buf_cap - (int64_t)buf_byte_offset) {
    return 0;
  }
  if (elem_count == 0) {
    return 1;
  }
  /* Critical section: zero JNI calls, zero GIL release until Release. */
  pinned = (*env)->GetPrimitiveArrayCritical(env, arr, NULL);
  if (pinned == NULL) {
    jni_capture_exception(env);
    return 0;
  }
  arr_ptr = (uint8_t *)pinned + (size_t)arr_byte_off;
  if (to_buf) {
    memcpy(buf_addr + (size_t)buf_byte_offset, arr_ptr, (size_t)byte_len);
    (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, JNI_ABORT);
  } else {
    memcpy(arr_ptr, buf_addr + (size_t)buf_byte_offset, (size_t)byte_len);
    (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, 0);
  }
  return 1;
}

static int32_t array_region_slice_impl(void *array_obj, int32_t kind,
                                       int32_t arr_offset, void *buf,
                                       int32_t buf_len, int32_t buf_offset,
                                       int32_t len, int32_t store) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jarray arr;
  int32_t arr_len;
  int32_t avail;
  int32_t esz;
  int64_t bytes;
  uint64_t buf_byte_off;
  uint64_t arr_byte_off;
  uint8_t *buf_ptr;
  if (env == NULL || array_obj == NULL || buf == NULL || arr_offset < 0 ||
      buf_offset < 0 || len <= 0 || buf_offset >= buf_len) {
    return 0;
  }
  esz = elem_size(kind);
  if (esz == 0) {
    return 0;
  }
  avail = buf_len - buf_offset;
  if (len > avail) {
    len = avail;
  }
  arr = (jarray)peer(array_obj);
  if (arr == NULL) {
    return 0;
  }
  arr_len = (int32_t)(*env)->GetArrayLength(env, arr);
  if ((*env)->ExceptionCheck(env)) {
    jni_capture_exception(env);
    return 0;
  }
  if (arr_offset >= arr_len) {
    return 0;
  }
  avail = arr_len - arr_offset;
  if (len > avail) {
    len = avail;
  }
  if (len <= 0) {
    return 0;
  }
  buf_byte_off = (uint64_t)(uint32_t)buf_offset * (uint64_t)(uint32_t)esz;
  arr_byte_off = (uint64_t)(uint32_t)arr_offset * (uint64_t)(uint32_t)esz;
  bytes = (int64_t)len * (int64_t)esz;
  if (buf_byte_off > (uint64_t)SIZE_MAX || arr_byte_off > (uint64_t)SIZE_MAX ||
      (uint64_t)bytes > (uint64_t)SIZE_MAX) {
    return 0;
  }
  buf_ptr = (uint8_t *)buf + (size_t)buf_byte_off;
  if (bytes >= 65536) {
    void *pinned = (*env)->GetPrimitiveArrayCritical(env, arr, NULL);
    if (pinned == NULL) {
      jni_capture_exception(env);
      return 0;
    }
    if (store) {
      memcpy((uint8_t *)pinned + (size_t)arr_byte_off, buf_ptr, (size_t)bytes);
      (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, 0);
    } else {
      memcpy(buf_ptr, (uint8_t *)pinned + (size_t)arr_byte_off, (size_t)bytes);
      (*env)->ReleasePrimitiveArrayCritical(env, arr, pinned, JNI_ABORT);
    }
    return len;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (store) {
      region_set(env, arr, kind, arr_offset, buf_ptr, len);
    } else {
      region_get(env, arr, kind, arr_offset, buf_ptr, len);
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return len;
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

int32_t jni_byte_array_get_one(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_byte_array_set_one(void *array_obj, int32_t index, int32_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

int32_t jni_prim_array_get_one_bool(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_prim_array_set_one_bool(void *array_obj, int32_t index,
                                 int32_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

int32_t jni_prim_array_get_one_char(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_prim_array_set_one_char(void *array_obj, int32_t index,
                                 int32_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

int32_t jni_prim_array_get_one_short(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_prim_array_set_one_short(void *array_obj, int32_t index,
                                  int32_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

int32_t jni_prim_array_get_one_int(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_prim_array_set_one_int(void *array_obj, int32_t index, int32_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

int64_t jni_prim_array_get_one_long(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0;
}

void jni_prim_array_set_one_long(void *array_obj, int32_t index,
                                 int64_t value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

float jni_prim_array_get_one_float(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0.0f;
}

void jni_prim_array_set_one_float(void *array_obj, int32_t index, float value) {
  (void)array_obj;
  (void)index;
  (void)value;
}

double jni_prim_array_get_one_double(void *array_obj, int32_t index) {
  (void)array_obj;
  (void)index;
  return 0.0;
}

void jni_prim_array_set_one_double(void *array_obj, int32_t index,
                                   double value) {
  (void)array_obj;
  (void)index;
  (void)value;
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

void *jni_new_direct_byte_buffer(uint64_t addr, int64_t capacity) {
  (void)addr;
  (void)capacity;
  return NULL;
}

void *jni_alloc_direct_buffer(int64_t capacity) {
  (void)capacity;
  return NULL;
}

uint64_t jni_direct_buffer_address(void *buf_obj) {
  (void)buf_obj;
  return 0;
}

int64_t jni_direct_buffer_capacity(void *buf_obj) {
  (void)buf_obj;
  return -1;
}

int32_t jni_direct_buffer_copy_bytes(void *buf_obj, int64_t offset,
                                     uint8_t *bytes, int32_t bytes_start,
                                     int32_t len, int32_t store) {
  (void)buf_obj;
  (void)offset;
  (void)bytes;
  (void)bytes_start;
  (void)len;
  (void)store;
  return -1;
}

int32_t jni_direct_buffer_copy_u8(void *buf_obj, int64_t offset,
                                  uint8_t *bytes, int32_t bytes_start,
                                  int32_t len, int32_t store) {
  (void)buf_obj;
  (void)offset;
  (void)bytes;
  (void)bytes_start;
  (void)len;
  (void)store;
  return -1;
}

moonbit_bytes_t jni_direct_buffer_read_new(void *buf_obj, int64_t offset,
                                           int32_t len, int32_t *out_ok) {
  (void)buf_obj;
  (void)offset;
  (void)len;
  if (out_ok != NULL && (int32_t)Moonbit_array_length(out_ok) >= 1) {
    out_ok[0] = 0;
  }
  return moonbit_make_bytes(0, 0);
}

int32_t jni_prim_array_blit_direct_buffer(void *array_obj, int32_t kind,
                                          int32_t arr_offset, void *buf_obj,
                                          int32_t buf_byte_offset,
                                          int32_t elem_count, int32_t to_buf) {
  (void)array_obj;
  (void)kind;
  (void)arr_offset;
  (void)buf_obj;
  (void)buf_byte_offset;
  (void)elem_count;
  (void)to_buf;
  return 0;
}

static int32_t array_region_slice_impl(void *array_obj, int32_t kind,
                                       int32_t arr_offset, void *buf,
                                       int32_t buf_len, int32_t buf_offset,
                                       int32_t len, int32_t store) {
  (void)array_obj;
  (void)kind;
  (void)arr_offset;
  (void)buf;
  (void)buf_len;
  (void)buf_offset;
  (void)len;
  (void)store;
  return 0;
}

#endif

int32_t jni_array_region_bytes(void *array_obj, int32_t kind, int32_t start,
                               uint8_t *buf, int32_t len, int32_t store) {
  int esz = elem_size(kind);
  if (buf == NULL || start < 0 || len < 0 || esz == 0) {
    return -1;
  }
  if ((int64_t)len * (int64_t)esz > (int64_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_u8(void *array_obj, int32_t kind, int32_t start,
                            uint8_t *buf, int32_t len, int32_t store) {
  int esz = elem_size(kind);
  if (buf == NULL || start < 0 || len < 0 || esz != 1) {
    return -1;
  }
  if (len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

moonbit_bytes_t jni_byte_array_read_new(void *array_obj, int32_t start,
                                        int32_t len) {
  moonbit_bytes_t out;
  if (len <= 0 || start < 0) {
    return moonbit_make_bytes(0, 0);
  }
  out = moonbit_make_bytes(len, 0);
  (void)jni_array_region(array_obj, 1, start, out, len, 0);
  return out;
}

int32_t jni_array_region_bytes_slice(void *array_obj, int32_t kind,
                                     int32_t start, uint8_t *buf,
                                     int32_t buf_offset, int32_t len,
                                     int32_t store) {
  int32_t buf_len;
  int esz = elem_size(kind);
  if (buf == NULL || start < 0 || buf_offset < 0 || len < 0 || esz == 0) {
    return -1;
  }
  buf_len = (int32_t)Moonbit_array_length(buf);
  if (buf_offset > buf_len ||
      (int64_t)len * (int64_t)esz > (int64_t)(buf_len - buf_offset)) {
    return -1;
  }
#ifdef __ANDROID__
  {
    JNIEnv *env = (JNIEnv *)jni_current_env();
    jarray arr;
    int32_t arr_len;
    if (env == NULL || array_obj == NULL) {
      return -1;
    }
    arr = (jarray)peer(array_obj);
    if (arr == NULL) {
      return -1;
    }
    arr_len = (int32_t)(*env)->GetArrayLength(env, arr);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
    if (start > arr_len || len > arr_len - start) {
      return -1;
    }
  }
#endif
  return jni_array_region(array_obj, kind, start, buf + buf_offset, len, store);
}

int32_t jni_array_region_i32(void *array_obj, int32_t kind, int32_t start,
                             int32_t *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 4 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_i64(void *array_obj, int32_t kind, int32_t start,
                             int64_t *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 8 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_f32(void *array_obj, int32_t kind, int32_t start,
                             float *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 4 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_f64(void *array_obj, int32_t kind, int32_t start,
                             double *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 8 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_u16(void *array_obj, int32_t kind, int32_t start,
                             uint16_t *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 2 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_i16(void *array_obj, int32_t kind, int32_t start,
                             int16_t *buf, int32_t len, int32_t store) {
  if (buf == NULL || start < 0 || len < 0 || elem_size(kind) != 2 ||
      len > (int32_t)Moonbit_array_length(buf)) {
    return -1;
  }
  return jni_array_region(array_obj, kind, start, buf, len, store);
}

int32_t jni_array_region_slice_bytes(void *array_obj, int32_t kind,
                                     int32_t start, moonbit_bytes_t buf,
                                     int32_t buf_offset, int32_t len,
                                     int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 1) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_u8(void *array_obj, int32_t kind, int32_t start,
                                  uint8_t *buf, int32_t buf_offset, int32_t len,
                                  int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 1) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_u16(void *array_obj, int32_t kind, int32_t start,
                                   uint16_t *buf, int32_t buf_offset,
                                   int32_t len, int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 2) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_i16(void *array_obj, int32_t kind, int32_t start,
                                   int16_t *buf, int32_t buf_offset,
                                   int32_t len, int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 2) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_i32(void *array_obj, int32_t kind, int32_t start,
                                   int32_t *buf, int32_t buf_offset,
                                   int32_t len, int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 4) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_i64(void *array_obj, int32_t kind, int32_t start,
                                   int64_t *buf, int32_t buf_offset,
                                   int32_t len, int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 8) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_f32(void *array_obj, int32_t kind, int32_t start,
                                   float *buf, int32_t buf_offset, int32_t len,
                                   int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 4) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}

int32_t jni_array_region_slice_f64(void *array_obj, int32_t kind, int32_t start,
                                   double *buf, int32_t buf_offset, int32_t len,
                                   int32_t store) {
  int32_t buf_len = buf == NULL ? 0 : (int32_t)Moonbit_array_length(buf);
  if (elem_size(kind) != 8) {
    return 0;
  }
  return array_region_slice_impl(array_obj, kind, start, buf, buf_len,
                                 buf_offset, len, store);
}
