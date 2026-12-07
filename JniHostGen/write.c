#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"

static moonbit_string_t from_env(const char *key, const char *fallback) {
  const char *dir = getenv(key);
  int32_t n;
  int32_t i;
  moonbit_string_t out;
  if (dir == NULL || dir[0] == '\0') {
    dir = fallback;
  }
  n = (int32_t)strlen(dir);
  out = moonbit_make_string(n, 0);
  for (i = 0; i < n; i++) {
    out[i] = (uint16_t)(uint8_t)dir[i];
  }
  return out;
}

moonbit_string_t jni_host_dir(void) {
  return from_env("JNI_HOST_DIR", "out/host-classes");
}

moonbit_string_t jni_lib_name(void) {
  return from_env("JNI_LIB_NAME", "mbt_hello");
}

void jni_write_bytes(moonbit_string_t path, moonbit_bytes_t data) {
  char narrow[512];
  int32_t n;
  int32_t i;
  FILE *out;
  if (path == NULL || data == NULL) {
    return;
  }
  n = Moonbit_array_length(path);
  if (n <= 0 || n >= (int32_t)sizeof(narrow)) {
    return;
  }
  for (i = 0; i < n; i++) {
    narrow[i] = (char)path[i];
  }
  narrow[n] = '\0';
  out = fopen(narrow, "wb");
  if (out == NULL) {
    perror(narrow);
    return;
  }
  fwrite(data, 1, (size_t)Moonbit_array_length(data), out);
  fclose(out);
}
moonbit_string_t jni_stub_list(void) { return from_env("JNI_STUBS", ""); }

moonbit_string_t jni_stub_load_lib(void) {
  return from_env("JNI_STUB_LOAD_LIB", "");
}

/* ASCII text of one file ("" when unreadable). */
moonbit_string_t jni_read_text(moonbit_string_t path) {
  char narrow[512];
  int32_t n;
  int32_t i;
  FILE *in;
  long size;
  size_t got;
  char *raw;
  moonbit_string_t out;
  if (path == NULL) {
    return moonbit_make_string(0, 0);
  }
  n = Moonbit_array_length(path);
  if (n <= 0 || n >= (int32_t)sizeof(narrow)) {
    return moonbit_make_string(0, 0);
  }
  for (i = 0; i < n; i++) {
    narrow[i] = (char)path[i];
  }
  narrow[n] = '\0';
  in = fopen(narrow, "rb");
  if (in == NULL) {
    perror(narrow);
    return moonbit_make_string(0, 0);
  }
  if (fseek(in, 0, SEEK_END) != 0) {
    fclose(in);
    return moonbit_make_string(0, 0);
  }
  size = ftell(in);
  if (size < 0 || (uint64_t)size > (uint64_t)INT32_MAX ||
      fseek(in, 0, SEEK_SET) != 0) {
    fclose(in);
    return moonbit_make_string(0, 0);
  }
  if (size == 0) {
    fclose(in);
    return moonbit_make_string(0, 0);
  }
  raw = (char *)malloc((size_t)size);
  if (raw == NULL) {
    fclose(in);
    return moonbit_make_string(0, 0);
  }
  got = fread(raw, 1, (size_t)size, in);
  fclose(in);
  out = moonbit_make_string((int32_t)got, 0);
  for (i = 0; i < (int32_t)got; i++) {
    out[i] = (uint16_t)(uint8_t)raw[i];
  }
  free(raw);
  return out;
}
