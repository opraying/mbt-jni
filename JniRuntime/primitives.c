/* Core JNI escape-hatch primitives (Workstream 1). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"

#ifdef __ANDROID__

#include "runtime.h"

_Static_assert(sizeof(jvalue) == 8, "jvalue must match 8-byte Args slot");

extern uint64_t jni_object_peer(void *external);

static jobject peer(void *external) {
  return (jobject)(uintptr_t)jni_object_peer(external);
}

static int prep_slots(int64_t *slots, int32_t n, const jvalue **out) {
  if (n <= 0) {
    *out = NULL;
    return 1;
  }
  if (slots == NULL || (int32_t)Moonbit_array_length(slots) < n) {
    *out = NULL;
    return 0;
  }
  *out = (const jvalue *)slots;
  return 1;
}

/* 1. Java Monitor */

int32_t jni_monitor_enter(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(obj);
  jint rc;
  if (env == NULL || target == NULL) {
    return -1;
  }
  {
    /* Release GIL BEFORE blocking on Java MonitorEnter to avoid lock-order deadlock. */
    JNI_GIL_RELEASE_SCOPE;
    rc = (*env)->MonitorEnter(env, target);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  return (int32_t)rc;
}

int32_t jni_monitor_exit(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(obj);
  jint rc;
  if (env == NULL || target == NULL) {
    return -1;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    rc = (*env)->MonitorExit(env, target);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  return (int32_t)rc;
}

/* 2. Local Reference Capacity & Full JLocal Lifecycle */

int32_t jni_ensure_local_capacity(int32_t capacity) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jint rc;
  if (env == NULL || capacity < 0) {
    return -1;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    rc = (*env)->EnsureLocalCapacity(env, (jint)capacity);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return -1;
    }
  }
  return (int32_t)rc;
}

void *jni_local_null(void) { return NULL; }

int32_t jni_local_is_null(void *local_ref) { return local_ref == NULL ? 1 : 0; }

void jni_local_delete(void *local_ref) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  if (env == NULL || local_ref == NULL) {
    return;
  }
  (*env)->DeleteLocalRef(env, (jobject)local_ref);
}

void *jni_local_from_jobject(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(obj);
  jobject local_ref = NULL;
  if (env == NULL || target == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    local_ref = (*env)->NewLocalRef(env, target);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (local_ref != NULL) {
        (*env)->DeleteLocalRef(env, local_ref);
      }
      return NULL;
    }
  }
  return (void *)local_ref;
}

void *jni_prim_call_local(void *recv, void *mid, int32_t n, int64_t *slots) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(recv);
  jobject out = NULL;
  const jvalue *args;
  if (env == NULL || target == NULL || mid == NULL || n < 0 || n > 32) {
    return NULL;
  }
  if (!prep_slots(slots, n, &args)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    out = (*env)->CallObjectMethodA(env, target, (jmethodID)mid, args);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  return (void *)out;
}

void *jni_prim_call_static_local(void *cls, void *mid, int32_t n,
                                 int64_t *slots) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass target = (jclass)peer(cls);
  jobject out = NULL;
  const jvalue *args;
  if (env == NULL || target == NULL || mid == NULL || n < 0 || n > 32) {
    return NULL;
  }
  if (!prep_slots(slots, n, &args)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    out = (*env)->CallStaticObjectMethodA(env, target, (jmethodID)mid, args);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  return (void *)out;
}

void *jni_prim_new_object_local(void *cls, void *mid, int32_t n,
                                int64_t *slots) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass target = (jclass)peer(cls);
  jobject out = NULL;
  const jvalue *args;
  if (env == NULL || target == NULL || mid == NULL || n < 0 || n > 32) {
    return NULL;
  }
  if (!prep_slots(slots, n, &args)) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    out = (*env)->NewObjectA(env, target, (jmethodID)mid, args);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  return (void *)out;
}

void *jni_prim_field_get_local(void *recv, void *fid, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(recv);
  jobject out = NULL;
  if (env == NULL || target == NULL || fid == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    if (is_static) {
      out = (*env)->GetStaticObjectField(env, (jclass)target, (jfieldID)fid);
    } else {
      out = (*env)->GetObjectField(env, target, (jfieldID)fid);
    }
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  return (void *)out;
}

/* 3. Reflection, Hierarchy, Raw Alloc & Exception Primitives */

int32_t jni_object_ref_type(void *obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(obj);
  jobjectRefType rt;
  if (env == NULL || target == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    rt = (*env)->GetObjectRefType(env, target);
  }
  switch (rt) {
  case JNILocalRefType:
    return 1;
  case JNIGlobalRefType:
    return 2;
  case JNIWeakGlobalRefType:
    return 3;
  default:
    return 0;
  }
}

void *jni_get_superclass(void *cls) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass sub = (jclass)peer(cls);
  jclass sup = NULL;
  if (env == NULL || sub == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    sup = (*env)->GetSuperclass(env, sub);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (sup != NULL) {
        (*env)->DeleteLocalRef(env, sup);
      }
      return NULL;
    }
  }
  if (sup == NULL) {
    return NULL;
  }
  return jni_promote(env, sup);
}

int32_t jni_is_assignable_from(void *sub_cls, void *sup_cls) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass sub = (jclass)peer(sub_cls);
  jclass sup = (jclass)peer(sup_cls);
  jboolean ok = JNI_FALSE;
  if (env == NULL || sub == NULL || sup == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    ok = (*env)->IsAssignableFrom(env, sub, sup);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return ok ? 1 : 0;
}

int32_t jni_is_instance_of_class(void *obj, void *cls) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(obj);
  jclass target_cls = (jclass)peer(cls);
  jboolean ok = JNI_FALSE;
  if (env == NULL || target == NULL || target_cls == NULL) {
    return 0;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    ok = (*env)->IsInstanceOf(env, target, target_cls);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return 0;
    }
  }
  return ok ? 1 : 0;
}

void *jni_alloc_object(void *cls) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass target_cls = (jclass)peer(cls);
  jobject out = NULL;
  if (env == NULL || target_cls == NULL) {
    return NULL;
  }
  {
    /* Guard against non-instantiable classes (interface/abstract/array/primitive):
     * ART -Xcheck:jni aborts instead of throwing InstantiationException if
     * AllocObject is called on them. */
    JNI_GIL_RELEASE_SCOPE;
    jclass cls_cls = (*env)->FindClass(env, "java/lang/Class");
    if (cls_cls != NULL) {
      jmethodID m_mods = (*env)->GetMethodID(env, cls_cls, "getModifiers", "()I");
      jmethodID m_arr = NULL;
      jmethodID m_prim = NULL;
      if ((*env)->ExceptionCheck(env)) {
        jni_capture_exception(env);
        (*env)->DeleteLocalRef(env, cls_cls);
        return NULL;
      }
      if (m_mods != NULL) {
        m_arr = (*env)->GetMethodID(env, cls_cls, "isArray", "()Z");
        if ((*env)->ExceptionCheck(env)) {
          jni_capture_exception(env);
          (*env)->DeleteLocalRef(env, cls_cls);
          return NULL;
        }
      }
      if (m_arr != NULL) {
        m_prim = (*env)->GetMethodID(env, cls_cls, "isPrimitive", "()Z");
        if ((*env)->ExceptionCheck(env)) {
          jni_capture_exception(env);
          (*env)->DeleteLocalRef(env, cls_cls);
          return NULL;
        }
      }
      if (m_mods != NULL && m_arr != NULL && m_prim != NULL) {
        jint mods = (*env)->CallIntMethod(env, target_cls, m_mods);
        if ((*env)->ExceptionCheck(env)) {
          jni_capture_exception(env);
          (*env)->DeleteLocalRef(env, cls_cls);
          return NULL;
        }
        jboolean is_arr = (*env)->CallBooleanMethod(env, target_cls, m_arr);
        if ((*env)->ExceptionCheck(env)) {
          jni_capture_exception(env);
          (*env)->DeleteLocalRef(env, cls_cls);
          return NULL;
        }
        jboolean is_prim = (*env)->CallBooleanMethod(env, target_cls, m_prim);
        (*env)->DeleteLocalRef(env, cls_cls);
        if ((*env)->ExceptionCheck(env)) {
          jni_capture_exception(env);
          return NULL;
        }
        /* Modifier.INTERFACE (0x0200) | Modifier.ABSTRACT (0x0400) */
        if ((mods & 0x0600) != 0 || is_arr || is_prim) {
          jclass ie_cls =
              (*env)->FindClass(env, "java/lang/InstantiationException");
          if (ie_cls != NULL) {
            (*env)->ThrowNew(env, ie_cls, "cannot allocate non-concrete class");
            (*env)->DeleteLocalRef(env, ie_cls);
          }
          if ((*env)->ExceptionCheck(env)) {
            jni_capture_exception(env);
          }
          return NULL;
        }
      } else {
        (*env)->DeleteLocalRef(env, cls_cls);
      }
    } else if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return NULL;
    }
    out = (*env)->AllocObject(env, target_cls);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  if (out == NULL) {
    return NULL;
  }
  return jni_promote(env, out);
}

void *jni_from_reflected_method(void *method_obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(method_obj);
  jmethodID mid = NULL;
  if (env == NULL || target == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    mid = (*env)->FromReflectedMethod(env, target);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return NULL;
    }
  }
  return (void *)mid;
}

void *jni_to_reflected_method(void *cls, void *mid, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass target_cls = (jclass)peer(cls);
  jobject out = NULL;
  if (env == NULL || target_cls == NULL || mid == NULL) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    out = (*env)->ToReflectedMethod(env, target_cls, (jmethodID)mid,
                                    is_static ? JNI_TRUE : JNI_FALSE);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  if (out == NULL) {
    return NULL;
  }
  return jni_promote(env, out);
}

void *jni_from_reflected_field(void *field_obj) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject target = peer(field_obj);
  jfieldID fid = NULL;
  if (env == NULL || target == NULL) {
    return NULL;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    fid = (*env)->FromReflectedField(env, target);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      return NULL;
    }
  }
  return (void *)fid;
}

void *jni_to_reflected_field(void *cls, void *fid, int32_t is_static) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jclass target_cls = (jclass)peer(cls);
  jobject out = NULL;
  if (env == NULL || target_cls == NULL || fid == NULL) {
    return NULL;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    out = (*env)->ToReflectedField(env, target_cls, (jfieldID)fid,
                                   is_static ? JNI_TRUE : JNI_FALSE);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (out != NULL) {
        (*env)->DeleteLocalRef(env, out);
      }
      return NULL;
    }
  }
  if (out == NULL) {
    return NULL;
  }
  return jni_promote(env, out);
}

void jni_throw_new(moonbit_bytes_t class_slash, moonbit_string_t message) {
  static const jchar empty_jchar[1] = {0};
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  char cls_buf[512];
  char *cls_heap = NULL;
  const char *cls_name = NULL;
  jsize msg_len;
  jclass cls = NULL;
  jstring jmsg = NULL;
  jmethodID ctor = NULL;
  jthrowable ex = NULL;
  if (env == NULL) {
    return;
  }
  if (!jni_bytes_to_cstr(class_slash, cls_buf, sizeof(cls_buf), &cls_heap,
                         &cls_name) ||
      cls_name[0] == '\0') {
    jni_cstr_free(cls_heap);
    return;
  }
  msg_len = message != NULL ? (jsize)Moonbit_array_length(message) : 0;
  {
    JNI_GIL_RELEASE_SCOPE;
    cls = jni_find_class_any(env, cls_name);
    if (cls == NULL) {
      jclass ncd = (*env)->FindClass(env, "java/lang/NoClassDefFoundError");
      if (ncd != NULL) {
        (*env)->ThrowNew(env, ncd, cls_name);
        (*env)->DeleteLocalRef(env, ncd);
        if ((*env)->ExceptionCheck(env)) {
          jthrowable thrown = (*env)->ExceptionOccurred(env);
          (*env)->ExceptionClear(env);
          if (thrown != NULL) {
            jni_stash_throwable_local(env, thrown);
            (*env)->DeleteLocalRef(env, thrown);
          }
        }
      } else if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
      }
      jni_cstr_free(cls_heap);
      return;
    }
    jmsg = (*env)->NewString(env, message != NULL ? message : empty_jchar,
                             msg_len);
    if ((*env)->ExceptionCheck(env) || jmsg == NULL) {
      if ((*env)->ExceptionCheck(env)) {
        jni_capture_exception(env);
      }
      if (jmsg != NULL) {
        (*env)->DeleteLocalRef(env, jmsg);
      }
      (*env)->DeleteLocalRef(env, cls);
      jni_cstr_free(cls_heap);
      return;
    }
    ctor = (*env)->GetMethodID(env, cls, "<init>", "(Ljava/lang/String;)V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      ctor = NULL;
    }
    if (ctor != NULL) {
      ex = (jthrowable)(*env)->NewObject(env, cls, ctor, jmsg);
      if ((*env)->ExceptionCheck(env)) {
        jni_capture_exception(env);
        if (ex != NULL) {
          (*env)->DeleteLocalRef(env, ex);
        }
        (*env)->DeleteLocalRef(env, jmsg);
        (*env)->DeleteLocalRef(env, cls);
        jni_cstr_free(cls_heap);
        return;
      }
      if (ex != NULL) {
        jni_stash_throwable_local(env, ex);
        (*env)->DeleteLocalRef(env, ex);
        (*env)->DeleteLocalRef(env, jmsg);
        (*env)->DeleteLocalRef(env, cls);
        jni_cstr_free(cls_heap);
        return;
      }
    }
    {
      const char *utf8 = (*env)->GetStringUTFChars(env, jmsg, NULL);
      char fallback_buf[512];
      fallback_buf[0] = '\0';
      if (utf8 != NULL) {
        size_t len = strlen(utf8);
        if (len >= sizeof(fallback_buf)) {
          len = sizeof(fallback_buf) - 1;
        }
        memcpy(fallback_buf, utf8, len);
        fallback_buf[len] = '\0';
        (*env)->ReleaseStringUTFChars(env, jmsg, utf8);
      }
      (*env)->ThrowNew(env, cls, fallback_buf);
      if ((*env)->ExceptionCheck(env)) {
        jthrowable thrown = (*env)->ExceptionOccurred(env);
        (*env)->ExceptionClear(env);
        if (thrown != NULL) {
          jni_stash_throwable_local(env, thrown);
          (*env)->DeleteLocalRef(env, thrown);
        }
      }
    }
    (*env)->DeleteLocalRef(env, jmsg);
    (*env)->DeleteLocalRef(env, cls);
  }
  jni_cstr_free(cls_heap);
}

void jni_rethrow(void *throwable) {
  JNIEnv *env = (JNIEnv *)jni_ensure_env();
  jobject ex = peer(throwable);
  jobject local_ex = NULL;
  if (env == NULL || ex == NULL) {
    return;
  }
  {
    JNI_GIL_LEAF_SCOPE;
    local_ex = (*env)->NewLocalRef(env, ex);
    if ((*env)->ExceptionCheck(env)) {
      jni_capture_exception(env);
      if (local_ex != NULL) {
        (*env)->DeleteLocalRef(env, local_ex);
      }
      return;
    }
    if (local_ex != NULL) {
      jni_stash_throwable_local(env, (jthrowable)local_ex);
      (*env)->DeleteLocalRef(env, local_ex);
    }
  }
}

#else /* Host stubs */

int32_t jni_monitor_enter(void *obj) {
  (void)obj;
  return -1;
}

int32_t jni_monitor_exit(void *obj) {
  (void)obj;
  return -1;
}

int32_t jni_ensure_local_capacity(int32_t capacity) {
  (void)capacity;
  return -1;
}

void *jni_local_null(void) { return NULL; }

int32_t jni_local_is_null(void *local_ref) { return local_ref == NULL ? 1 : 0; }

void jni_local_delete(void *local_ref) { (void)local_ref; }

void *jni_local_from_jobject(void *obj) {
  (void)obj;
  return NULL;
}

void *jni_prim_call_local(void *recv, void *mid, int32_t n, int64_t *slots) {
  (void)recv;
  (void)mid;
  (void)n;
  (void)slots;
  return NULL;
}

void *jni_prim_call_static_local(void *cls, void *mid, int32_t n,
                                 int64_t *slots) {
  (void)cls;
  (void)mid;
  (void)n;
  (void)slots;
  return NULL;
}

void *jni_prim_new_object_local(void *cls, void *mid, int32_t n,
                                int64_t *slots) {
  (void)cls;
  (void)mid;
  (void)n;
  (void)slots;
  return NULL;
}

void *jni_prim_field_get_local(void *recv, void *fid, int32_t is_static) {
  (void)recv;
  (void)fid;
  (void)is_static;
  return NULL;
}

int32_t jni_object_ref_type(void *obj) {
  (void)obj;
  return 0;
}

void *jni_get_superclass(void *cls) {
  (void)cls;
  return NULL;
}

int32_t jni_is_assignable_from(void *sub_cls, void *sup_cls) {
  (void)sub_cls;
  (void)sup_cls;
  return 0;
}

int32_t jni_is_instance_of_class(void *obj, void *cls) {
  (void)obj;
  (void)cls;
  return 0;
}

void *jni_alloc_object(void *cls) {
  (void)cls;
  return NULL;
}

void *jni_from_reflected_method(void *method_obj) {
  (void)method_obj;
  return NULL;
}

void *jni_to_reflected_method(void *cls, void *mid, int32_t is_static) {
  (void)cls;
  (void)mid;
  (void)is_static;
  return NULL;
}

void *jni_from_reflected_field(void *field_obj) {
  (void)field_obj;
  return NULL;
}

void *jni_to_reflected_field(void *cls, void *fid, int32_t is_static) {
  (void)cls;
  (void)fid;
  (void)is_static;
  return NULL;
}

void jni_throw_new(moonbit_bytes_t class_slash, moonbit_string_t message) {
  (void)class_slash;
  (void)message;
}

void jni_rethrow(void *throwable) { (void)throwable; }

#endif
