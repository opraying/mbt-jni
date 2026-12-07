/* 8-byte JNI jvalue slots. No jni.h, so host tests can link this. */
#include <stdint.h>
#include <string.h>

#include "moonbit.h"

typedef union {
  int32_t i;
  int64_t j;
  float f;
  double d;
  void *l;
} jni_slot_t;

_Static_assert(sizeof(jni_slot_t) == 8, "jni slot must match jvalue");

static jni_slot_t *slot_at(uint8_t *buf, int32_t index) {
  return (jni_slot_t *)(buf + (size_t)index * 8);
}

static void store(uint8_t *buf, int32_t index, jni_slot_t slot) {
  memcpy(slot_at(buf, index), &slot, 8);
}

void jni_args_set_i32(uint8_t *buf, int32_t index, int32_t value) {
  jni_slot_t slot;
  memset(&slot, 0, sizeof(slot));
  slot.i = value;
  store(buf, index, slot);
}

int32_t jni_args_get_i32(uint8_t *buf, int32_t index) {
  jni_slot_t slot;
  memcpy(&slot, slot_at(buf, index), 8);
  return slot.i;
}

void jni_args_set_i64(uint8_t *buf, int32_t index, int64_t value) {
  jni_slot_t slot;
  memset(&slot, 0, sizeof(slot));
  slot.j = value;
  store(buf, index, slot);
}

int64_t jni_args_get_i64(uint8_t *buf, int32_t index) {
  jni_slot_t slot;
  memcpy(&slot, slot_at(buf, index), 8);
  return slot.j;
}

void jni_args_set_f32(uint8_t *buf, int32_t index, double value) {
  jni_slot_t slot;
  memset(&slot, 0, sizeof(slot));
  slot.f = (float)value;
  store(buf, index, slot);
}

double jni_args_get_f32(uint8_t *buf, int32_t index) {
  jni_slot_t slot;
  memcpy(&slot, slot_at(buf, index), 8);
  return (double)slot.f;
}

void jni_args_set_f64(uint8_t *buf, int32_t index, double value) {
  jni_slot_t slot;
  memset(&slot, 0, sizeof(slot));
  slot.d = value;
  store(buf, index, slot);
}

double jni_args_get_f64(uint8_t *buf, int32_t index) {
  jni_slot_t slot;
  memcpy(&slot, slot_at(buf, index), 8);
  return slot.d;
}

void jni_args_set_ptr(uint8_t *buf, int32_t index, uint64_t value) {
  jni_slot_t slot;
  memset(&slot, 0, sizeof(slot));
  slot.l = (void *)(uintptr_t)value;
  store(buf, index, slot);
}

uint64_t jni_args_get_ptr(uint8_t *buf, int32_t index) {
  jni_slot_t slot;
  memcpy(&slot, slot_at(buf, index), 8);
  return (uint64_t)(uintptr_t)slot.l;
}

/* Payload of a MoonBit JObject: one global jobject. */
typedef struct {
  void *obj;
} jni_handle_t;

void *jni_null_method(void) { return NULL; }

int32_t jni_bytes_at(uint8_t *buf, int32_t index) {
  if (buf == NULL || index < 0 || index > (int32_t)Moonbit_array_length(buf)) {
    return 0;
  }
  return buf[index];
}

static void jni_null_object_finalize(void *p) { (void)p; }

void *jni_null_object(void) {
  jni_handle_t *h = (jni_handle_t *)moonbit_make_external_object(
      jni_null_object_finalize, sizeof(jni_handle_t));
  h->obj = NULL;
  return h;
}

void *jni_handle(void *obj) { return obj; }

uint64_t jni_object_peer(void *external) {
  if (external == NULL) {
    return 0;
  }
  return (uint64_t)(uintptr_t)((jni_handle_t *)external)->obj;
}

/* Empty on purpose. `#borrow` makes the call a use Perceus cannot delete. */
void jni_keepalive(void *obj) { (void)obj; }
