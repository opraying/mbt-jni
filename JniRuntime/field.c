#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"

/*
 * kind: 0 Z, 1 B, 2 C, 3 S, 4 I, 5 J, 6 F, 7 D.
 * Primitive get returns the value in the low bits of an int64.
 * Float bits are the raw IEEE bits, not a widened double.
 */

#ifdef __ANDROID__

#include <pthread.h>

#include "runtime.h"

extern uint64_t jni_object_peer(void *external);
extern void jni_abort_member(void *kind, void *owner, void *name, void *sig);

void *jni_null_field(void) { return NULL; }

int32_t jni_field_is_null(void *fid) { return fid == NULL ? 1 : 0; }

int32_t jni_field_available(moonbit_bytes_t owner, moonbit_bytes_t name,
                            moonbit_bytes_t sig, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jclass cls;
  jfieldID fid;
  if (env == NULL || owner == NULL || name == NULL || sig == NULL) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    cls = jni_find_class_any(env, (const char *)owner);
    if (cls == NULL) {
      return 0;
    }
    if (is_static) {
      fid = (*env)->GetStaticFieldID(env, cls, (const char *)name,
                                     (const char *)sig);
    } else {
      fid = (*env)->GetFieldID(env, cls, (const char *)name, (const char *)sig);
    }
    if ((*env)->ExceptionCheck(env) || fid == NULL) {
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
      }
      (*env)->DeleteLocalRef(env, cls);
      return 0;
    }
    (*env)->DeleteLocalRef(env, cls);
  }
  return 1;
}

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

void *jni_get_field_id(void *cls, moonbit_bytes_t name, moonbit_bytes_t sig,
                       int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jfieldID fid = NULL;
  if (env == NULL || cls == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (is_static) {
      fid = (*env)->GetStaticFieldID(env, (jclass)peer(cls), (const char *)name,
                                     (const char *)sig);
    } else {
      fid = (*env)->GetFieldID(env, (jclass)peer(cls), (const char *)name,
                               (const char *)sig);
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return NULL;
    }
  }
  return (void *)fid;
}

static int64_t read_prim(JNIEnv *env, jobject recv, jfieldID fid, int32_t kind,
                          int32_t is_static) {
  if (is_static) {
    jclass cls = (jclass)recv;
    switch (kind) {
    case 0:
      return (*env)->GetStaticBooleanField(env, cls, fid) ? 1 : 0;
    case 1:
      return (int64_t)(*env)->GetStaticByteField(env, cls, fid);
    case 2:
      return (int64_t)(uint16_t)(*env)->GetStaticCharField(env, cls, fid);
    case 3:
      return (int64_t)(*env)->GetStaticShortField(env, cls, fid);
    case 4:
      return (int64_t)(*env)->GetStaticIntField(env, cls, fid);
    case 5:
      return (int64_t)(*env)->GetStaticLongField(env, cls, fid);
    case 6: {
      jfloat f = (*env)->GetStaticFloatField(env, cls, fid);
      int32_t bits = 0;
      memcpy(&bits, &f, 4);
      return (int64_t)(uint32_t)bits;
    }
    default: {
      jdouble d = (*env)->GetStaticDoubleField(env, cls, fid);
      int64_t bits = 0;
      memcpy(&bits, &d, 8);
      return bits;
    }
    }
  }
  switch (kind) {
  case 0:
    return (*env)->GetBooleanField(env, recv, fid) ? 1 : 0;
  case 1:
    return (int64_t)(*env)->GetByteField(env, recv, fid);
  case 2:
    return (int64_t)(uint16_t)(*env)->GetCharField(env, recv, fid);
  case 3:
    return (int64_t)(*env)->GetShortField(env, recv, fid);
  case 4:
    return (int64_t)(*env)->GetIntField(env, recv, fid);
  case 5:
    return (int64_t)(*env)->GetLongField(env, recv, fid);
  case 6: {
    jfloat f = (*env)->GetFloatField(env, recv, fid);
    int32_t bits = 0;
    memcpy(&bits, &f, 4);
    return (int64_t)(uint32_t)bits;
  }
  default: {
    jdouble d = (*env)->GetDoubleField(env, recv, fid);
    int64_t bits = 0;
    memcpy(&bits, &d, 8);
    return bits;
  }
  }
}

static void write_prim(JNIEnv *env, jobject recv, jfieldID fid, int32_t kind,
                        int32_t is_static, int64_t bits) {
  if (is_static) {
    jclass cls = (jclass)recv;
    switch (kind) {
    case 0:
      (*env)->SetStaticBooleanField(env, cls, fid, bits != 0);
      return;
    case 1:
      (*env)->SetStaticByteField(env, cls, fid, (jbyte)bits);
      return;
    case 2:
      (*env)->SetStaticCharField(env, cls, fid, (jchar)bits);
      return;
    case 3:
      (*env)->SetStaticShortField(env, cls, fid, (jshort)bits);
      return;
    case 4:
      (*env)->SetStaticIntField(env, cls, fid, (jint)bits);
      return;
    case 5:
      (*env)->SetStaticLongField(env, cls, fid, (jlong)bits);
      return;
    case 6: {
      jfloat f;
      int32_t raw = (int32_t)bits;
      memcpy(&f, &raw, 4);
      (*env)->SetStaticFloatField(env, cls, fid, f);
      return;
    }
    default: {
      jdouble d;
      memcpy(&d, &bits, 8);
      (*env)->SetStaticDoubleField(env, cls, fid, d);
      return;
    }
    }
  }
  switch (kind) {
  case 0:
    (*env)->SetBooleanField(env, recv, fid, bits != 0);
    return;
  case 1:
    (*env)->SetByteField(env, recv, fid, (jbyte)bits);
    return;
  case 2:
    (*env)->SetCharField(env, recv, fid, (jchar)bits);
    return;
  case 3:
    (*env)->SetShortField(env, recv, fid, (jshort)bits);
    return;
  case 4:
    (*env)->SetIntField(env, recv, fid, (jint)bits);
    return;
  case 5:
    (*env)->SetLongField(env, recv, fid, (jlong)bits);
    return;
  case 6: {
    jfloat f;
    int32_t raw = (int32_t)bits;
    memcpy(&f, &raw, 4);
    (*env)->SetFloatField(env, recv, fid, f);
    return;
  }
  default: {
    jdouble d;
    memcpy(&d, &bits, 8);
    (*env)->SetDoubleField(env, recv, fid, d);
    return;
  }
  }
}

int64_t jni_field_get(void *recv, void *fid, int32_t kind, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  int64_t bits = 0;
  if (env == NULL || recv == NULL || fid == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    bits = read_prim(env, peer(recv), (jfieldID)fid, kind, is_static);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return bits;
}

void jni_field_set(void *recv, void *fid, int32_t kind, int32_t is_static,
                   int64_t bits) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  if (env == NULL || recv == NULL || fid == NULL) {
    return;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    write_prim(env, peer(recv), (jfieldID)fid, kind, is_static, bits);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
    }
  }
}

void *jni_field_get_obj(void *recv, void *fid, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject obj = NULL;
  if (env == NULL || recv == NULL || fid == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (is_static) {
      obj = (*env)->GetStaticObjectField(env, (jclass)peer(recv), (jfieldID)fid);
    } else {
      obj = (*env)->GetObjectField(env, peer(recv), (jfieldID)fid);
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (obj != NULL) {
        (*env)->DeleteLocalRef(env, obj);
      }
      return NULL;
    }
  }
  if (obj == NULL) {
    return NULL;
  }
  return jni_promote(env, obj);
}

void jni_field_set_obj(void *recv, void *fid, int32_t is_static, void *value) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  if (env == NULL || recv == NULL || fid == NULL) {
    return;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (is_static) {
      (*env)->SetStaticObjectField(env, (jclass)peer(recv), (jfieldID)fid,
                                   peer(value));
    } else {
      (*env)->SetObjectField(env, peer(recv), (jfieldID)fid, peer(value));
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
    }
  }
}

int32_t jni_same_object(void *a, void *b) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  if (env == NULL) {
    return 0;
  }
  return (*env)->IsSameObject(env, peer(a), peer(b)) ? 1 : 0;
}

typedef struct {
  char *name;
  jclass cls;
} jni_cast_slot;

static jni_cast_slot *g_cast_slots;
static int g_cast_n;
static int g_cast_cap;
static pthread_mutex_t g_cast_lock = PTHREAD_MUTEX_INITIALIZER;

static jclass jni_cached_class(JNIEnv *env, const char *name) {
  int i;
  jclass local;
  jclass global;
  jclass existing = NULL;
  pthread_mutex_lock(&g_cast_lock);
  for (i = 0; i < g_cast_n; i++) {
    if (strcmp(g_cast_slots[i].name, name) == 0) {
      existing = g_cast_slots[i].cls;
      pthread_mutex_unlock(&g_cast_lock);
      return existing;
    }
  }
  pthread_mutex_unlock(&g_cast_lock);
  {
    JNI_GIL_RELEASE_SCOPE;
    local = jni_find_class_any(env, name);
    if (local == NULL) {
      return NULL;
    }
    global = (jclass)(*env)->NewGlobalRef(env, local);
    (*env)->DeleteLocalRef(env, local);
    if (global == NULL) {
      return NULL;
    }
  }
  pthread_mutex_lock(&g_cast_lock);
  for (i = 0; i < g_cast_n; i++) {
    if (strcmp(g_cast_slots[i].name, name) == 0) {
      existing = g_cast_slots[i].cls;
      break;
    }
  }
  if (existing != NULL) {
    pthread_mutex_unlock(&g_cast_lock);
    {
      JNI_GIL_LEAF_SCOPE;
      (*env)->DeleteGlobalRef(env, global);
    }
    return existing;
  }
  if (g_cast_n == g_cast_cap) {
    int cap = g_cast_cap == 0 ? 32 : g_cast_cap * 2;
    jni_cast_slot *next = realloc(g_cast_slots, (size_t)cap * sizeof(jni_cast_slot));
    if (next == NULL) {
      pthread_mutex_unlock(&g_cast_lock);
      return global;
    }
    g_cast_slots = next;
    g_cast_cap = cap;
  }
  {
    char *dup = strdup(name);
    if (dup == NULL) {
      pthread_mutex_unlock(&g_cast_lock);
      return global;
    }
    g_cast_slots[g_cast_n].name = dup;
    g_cast_slots[g_cast_n].cls = global;
    g_cast_n += 1;
  }
  pthread_mutex_unlock(&g_cast_lock);
  return global;
}

int32_t jni_is_instance(void *obj, moonbit_bytes_t slash) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  jobject target;
  jclass cls;
  int ok;
  if (env == NULL || obj == NULL || slash == NULL) {
    return 0;
  }
  target = peer(obj);
  if (target == NULL) {
    return 0;
  }
  cls = jni_cached_class(env, (const char *)slash);
  if (cls == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    ok = (*env)->IsInstanceOf(env, target, cls);
  }
  return ok ? 1 : 0;
}

moonbit_string_t jni_object_to_string(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  static jclass object_cls;
  static jmethodID mid;
  jobject target;
  jstring text = NULL;
  jsize n = 0;
  int failed = 0;
  moonbit_string_t out;
  if (env == NULL || obj == NULL) {
    return moonbit_make_string(0, 0);
  }
  target = peer(obj);
  if (target == NULL) {
    return moonbit_make_string(0, 0);
  }
  if (mid == NULL) {
    JNI_GIL_LEAF_SCOPE;
    jclass local = (*env)->FindClass(env, "java/lang/Object");
    if (local != NULL) {
      object_cls = (jclass)(*env)->NewGlobalRef(env, local);
      (*env)->DeleteLocalRef(env, local);
      if (object_cls != NULL) {
        mid = (*env)->GetMethodID(env, object_cls, "toString",
                                  "()Ljava/lang/String;");
      }
    } else if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
    }
  }
  if (mid == NULL) {
    return moonbit_make_string(0, 0);
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    text = (jstring)(*env)->CallObjectMethod(env, target, mid);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (text != NULL) {
        (*env)->DeleteLocalRef(env, text);
        text = NULL;
      }
      failed = 1;
    } else if (text != NULL) {
      n = (*env)->GetStringLength(env, text);
      if ((*env)->ExceptionCheck(env)) {
        jni_capture_exception(env);
        (*env)->DeleteLocalRef(env, text);
        text = NULL;
        failed = 1;
      } else if (n <= 0) {
        (*env)->DeleteLocalRef(env, text);
        text = NULL;
      }
    }
  }
  if (failed || text == NULL) {
    return moonbit_make_string(0, 0);
  }
  out = moonbit_make_string_raw(n);
  {
    JNI_GIL_LEAF_SCOPE;
    (*env)->GetStringRegion(env, text, 0, n, out);
    (*env)->DeleteLocalRef(env, text);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      failed = 1;
    }
  }
  if (failed) {
    moonbit_decref(out);
    return moonbit_make_string(0, 0);
  }
  return out;
}

int32_t jni_identity_hash(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_current_env();
  static jclass system_cls;
  static jmethodID mid;
  jint hash;
  if (env == NULL || obj == NULL) {
    return 0;
  }
  if (mid == NULL) {
    jclass local = (*env)->FindClass(env, "java/lang/System");
    if (local == NULL) {
      return 0;
    }
    system_cls = (jclass)(*env)->NewGlobalRef(env, local);
    (*env)->DeleteLocalRef(env, local);
    mid = (*env)->GetStaticMethodID(env, system_cls, "identityHashCode",
                                    "(Ljava/lang/Object;)I");
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    hash = (*env)->CallStaticIntMethod(env, system_cls, mid, peer(obj));
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return (int32_t)hash;
}

#else

void *jni_null_field(void) { return NULL; }

int32_t jni_field_is_null(void *fid) { return fid == NULL ? 1 : 0; }

int32_t jni_field_available(void *owner, void *name, void *sig, int32_t is_static) {
  (void)owner;
  (void)name;
  (void)sig;
  (void)is_static;
  return 0;
}

void *jni_get_field_id(void *cls, void *name, void *sig, int32_t is_static) {
  (void)cls;
  (void)name;
  (void)sig;
  (void)is_static;
  return NULL;
}
int64_t jni_field_get(void *recv, void *fid, int32_t kind, int32_t is_static) {
  (void)recv;
  (void)fid;
  (void)kind;
  (void)is_static;
  return 0;
}
void jni_field_set(void *recv, void *fid, int32_t kind, int32_t is_static,
                   int64_t bits) {
  (void)recv;
  (void)fid;
  (void)kind;
  (void)is_static;
  (void)bits;
}
void *jni_field_get_obj(void *recv, void *fid, int32_t is_static) {
  (void)recv;
  (void)fid;
  (void)is_static;
  return NULL;
}
void jni_field_set_obj(void *recv, void *fid, int32_t is_static, void *value) {
  (void)recv;
  (void)fid;
  (void)is_static;
  (void)value;
}
int32_t jni_same_object(void *a, void *b) {
  (void)a;
  (void)b;
  return 0;
}
int32_t jni_is_instance(void *obj, void *slash) {
  (void)obj;
  (void)slash;
  return 0;
}
int32_t jni_identity_hash(void *obj) {
  (void)obj;
  return 0;
}
moonbit_string_t jni_object_to_string(void *obj) {
  (void)obj;
  return moonbit_make_string(0, 0);
}

#endif
