#include <dirent.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#include "moonbit.h"

typedef struct {
  uint32_t method;
  uint32_t comp_size;
  uint32_t uncomp_size;
  uint32_t local_off;
  char *name;
} jar_ent_t;

typedef struct {
  uint8_t *data;
  size_t size;
  jar_ent_t *ents;
  int count;
} jar_file_t;

void jni_jar_close(int64_t raw);

static uint16_t lu16(const uint8_t *p) {
  return (uint16_t)(p[0] | (p[1] << 8));
}

static uint32_t lu32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int find_eocd(const uint8_t *data, size_t size, size_t *off) {
  size_t max_back;
  size_t i;
  if (size < 22) {
    return 0;
  }
  max_back = size - 22;
  if (max_back > 65535) {
    max_back = 65535;
  }
  i = size - 22;
  for (;;) {
    if (data[i] == 0x50 && data[i + 1] == 0x4b && data[i + 2] == 0x05 && data[i + 3] == 0x06) {
      *off = i;
      return 1;
    }
    if (i == size - 22 - max_back) {
      return 0;
    }
    i -= 1;
  }
}

static int parse_cd(jar_file_t *jar) {
  size_t eocd;
  uint16_t count;
  uint32_t cd_size;
  uint32_t cd_off;
  size_t pos;
  int i;
  if (!find_eocd(jar->data, jar->size, &eocd)) {
    return 0;
  }
  count = lu16(jar->data + eocd + 10);
  cd_size = lu32(jar->data + eocd + 12);
  cd_off = lu32(jar->data + eocd + 16);
  if (cd_off == 0xffffffffu || cd_size == 0xffffffffu) {
    return 0;
  }
  if ((size_t)cd_off + (size_t)cd_size > jar->size) {
    return 0;
  }
  jar->ents = calloc((size_t)count, sizeof(jar_ent_t));
  if (jar->ents == NULL && count != 0) {
    return 0;
  }
  pos = cd_off;
  for (i = 0; i < (int)count; i++) {
    uint16_t method;
    uint32_t comp;
    uint32_t uncomp;
    uint16_t name_len;
    uint16_t extra_len;
    uint16_t comment_len;
    uint32_t local_off;
    if (pos + 46 > jar->size) {
      jar->count = i;
      return 0;
    }
    if (lu32(jar->data + pos) != 0x02014b50u) {
      jar->count = i;
      return 0;
    }
    method = lu16(jar->data + pos + 10);
    comp = lu32(jar->data + pos + 20);
    uncomp = lu32(jar->data + pos + 24);
    name_len = lu16(jar->data + pos + 28);
    extra_len = lu16(jar->data + pos + 30);
    comment_len = lu16(jar->data + pos + 32);
    local_off = lu32(jar->data + pos + 42);
    if (pos + 46 + name_len > jar->size) {
      jar->count = i;
      return 0;
    }
    jar->ents[i].method = method;
    jar->ents[i].comp_size = comp;
    jar->ents[i].uncomp_size = uncomp;
    jar->ents[i].local_off = local_off;
    jar->ents[i].name = malloc((size_t)name_len + 1);
    if (jar->ents[i].name == NULL) {
      jar->count = i;
      return 0;
    }
    memcpy(jar->ents[i].name, jar->data + pos + 46, name_len);
    jar->ents[i].name[name_len] = '\0';
    pos += 46u + name_len + extra_len + comment_len;
  }
  jar->count = (int)count;
  return 1;
}

static jar_file_t *jar_from_owned(uint8_t *data, size_t size) {
  jar_file_t *jar = calloc(1, sizeof(jar_file_t));
  if (jar == NULL) {
    free(data);
    return NULL;
  }
  jar->data = data;
  jar->size = size;
  if (!parse_cd(jar)) {
    jni_jar_close((int64_t)(intptr_t)jar);
    return NULL;
  }
  return jar;
}

static char *narrow(moonbit_string_t path) {
  int32_t n;
  int32_t i;
  char *out;
  if (path == NULL) {
    return NULL;
  }
  n = Moonbit_array_length(path);
  if (n < 0) {
    return NULL;
  }
  out = malloc((size_t)n + 1);
  if (out == NULL) {
    return NULL;
  }
  for (i = 0; i < n; i++) {
    out[i] = (char)path[i];
  }
  out[n] = '\0';
  return out;
}

int64_t jni_jar_open(moonbit_string_t path) {
  char *name;
  FILE *in;
  long sz;
  uint8_t *data;
  jar_file_t *jar;
  name = narrow(path);
  if (name == NULL) {
    return 0;
  }
  in = fopen(name, "rb");
  free(name);
  if (in == NULL) {
    return 0;
  }
  if (fseek(in, 0, SEEK_END) != 0) {
    fclose(in);
    return 0;
  }
  sz = ftell(in);
  if (sz < 22) {
    fclose(in);
    return 0;
  }
  if (fseek(in, 0, SEEK_SET) != 0) {
    fclose(in);
    return 0;
  }
  data = malloc((size_t)sz);
  if (data == NULL) {
    fclose(in);
    return 0;
  }
  if (fread(data, 1, (size_t)sz, in) != (size_t)sz) {
    free(data);
    fclose(in);
    return 0;
  }
  fclose(in);
  jar = jar_from_owned(data, (size_t)sz);
  return (int64_t)(intptr_t)jar;
}

int64_t jni_jar_open_bytes(moonbit_bytes_t data) {
  int32_t n;
  uint8_t *copy;
  jar_file_t *jar;
  if (data == NULL) {
    return 0;
  }
  n = Moonbit_array_length(data);
  if (n < 22) {
    return 0;
  }
  copy = malloc((size_t)n);
  if (copy == NULL) {
    return 0;
  }
  memcpy(copy, data, (size_t)n);
  jar = jar_from_owned(copy, (size_t)n);
  return (int64_t)(intptr_t)jar;
}

int32_t jni_jar_count(int64_t raw) {
  jar_file_t *jar = (jar_file_t *)(intptr_t)raw;
  if (jar == NULL) {
    return 0;
  }
  return jar->count;
}

moonbit_string_t jni_jar_name(int64_t raw, int32_t index) {
  jar_file_t *jar = (jar_file_t *)(intptr_t)raw;
  const char *name;
  int32_t n;
  int32_t i;
  moonbit_string_t out;
  if (jar == NULL || index < 0 || index >= jar->count || jar->ents[index].name == NULL) {
    return moonbit_make_string(0, 0);
  }
  name = jar->ents[index].name;
  n = (int32_t)strlen(name);
  out = moonbit_make_string(n, 0);
  for (i = 0; i < n; i++) {
    out[i] = (uint16_t)(uint8_t)name[i];
  }
  return out;
}

static moonbit_bytes_t copy_bytes(const uint8_t *src, int32_t n) {
  moonbit_bytes_t out = moonbit_make_bytes(n, 0);
  if (n > 0) {
    memcpy(out, src, (size_t)n);
  }
  return out;
}

static moonbit_bytes_t inflate_raw(const uint8_t *src, uint32_t comp, uint32_t uncomp) {
  z_stream strm;
  uint8_t *dst;
  int rc;
  moonbit_bytes_t out;
  if (uncomp > 0x20000000u) {
    return moonbit_make_bytes(0, 0);
  }
  dst = malloc(uncomp == 0 ? 1 : uncomp);
  if (dst == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  memset(&strm, 0, sizeof(strm));
  if (inflateInit2(&strm, -15) != Z_OK) {
    free(dst);
    return moonbit_make_bytes(0, 0);
  }
  strm.next_in = (Bytef *)src;
  strm.avail_in = comp;
  strm.next_out = dst;
  strm.avail_out = uncomp;
  rc = inflate(&strm, Z_FINISH);
  inflateEnd(&strm);
  if (rc != Z_STREAM_END || strm.total_out != uncomp) {
    free(dst);
    return moonbit_make_bytes(0, 0);
  }
  out = copy_bytes(dst, (int32_t)uncomp);
  free(dst);
  return out;
}

moonbit_bytes_t jni_jar_bytes(int64_t raw, int32_t index) {
  jar_file_t *jar = (jar_file_t *)(intptr_t)raw;
  jar_ent_t *ent;
  const uint8_t *local;
  uint16_t name_len;
  uint16_t extra_len;
  const uint8_t *payload;
  if (jar == NULL || index < 0 || index >= jar->count) {
    return moonbit_make_bytes(0, 0);
  }
  ent = &jar->ents[index];
  if ((size_t)ent->local_off + 30 > jar->size) {
    return moonbit_make_bytes(0, 0);
  }
  local = jar->data + ent->local_off;
  if (lu32(local) != 0x04034b50u) {
    return moonbit_make_bytes(0, 0);
  }
  name_len = lu16(local + 26);
  extra_len = lu16(local + 28);
  if ((size_t)ent->local_off + 30u + name_len + extra_len + ent->comp_size > jar->size) {
    return moonbit_make_bytes(0, 0);
  }
  payload = local + 30 + name_len + extra_len;
  if (ent->method == 0) {
    if (ent->comp_size > 0x20000000u) {
      return moonbit_make_bytes(0, 0);
    }
    return copy_bytes(payload, (int32_t)ent->comp_size);
  }
  if (ent->method == 8) {
    return inflate_raw(payload, ent->comp_size, ent->uncomp_size);
  }
  return moonbit_make_bytes(0, 0);
}

void jni_jar_close(int64_t raw) {
  jar_file_t *jar = (jar_file_t *)(intptr_t)raw;
  int i;
  if (jar == NULL) {
    return;
  }
  if (jar->ents != NULL) {
    for (i = 0; i < jar->count; i++) {
      free(jar->ents[i].name);
    }
    free(jar->ents);
  }
  free(jar->data);
  free(jar);
}

moonbit_bytes_t jni_deflate_raw(moonbit_bytes_t src) {
  z_stream strm;
  uLong bound;
  uint8_t *dst;
  int rc;
  moonbit_bytes_t out;
  int32_t n;
  if (src == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  n = Moonbit_array_length(src);
  bound = compressBound((uLong)n) + 16;
  dst = malloc(bound);
  if (dst == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  memset(&strm, 0, sizeof(strm));
  if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
    free(dst);
    return moonbit_make_bytes(0, 0);
  }
  strm.next_in = src;
  strm.avail_in = (uInt)n;
  strm.next_out = dst;
  strm.avail_out = (uInt)bound;
  rc = deflate(&strm, Z_FINISH);
  deflateEnd(&strm);
  if (rc != Z_STREAM_END) {
    free(dst);
    return moonbit_make_bytes(0, 0);
  }
  out = copy_bytes(dst, (int32_t)strm.total_out);
  free(dst);
  return out;
}

moonbit_bytes_t jni_read_file(moonbit_string_t path) {
  char *name;
  FILE *in;
  long sz;
  uint8_t *data;
  moonbit_bytes_t out;
  name = narrow(path);
  if (name == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  in = fopen(name, "rb");
  free(name);
  if (in == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(in, 0, SEEK_END) != 0) {
    fclose(in);
    return moonbit_make_bytes(0, 0);
  }
  sz = ftell(in);
  if (sz < 0 || (uint64_t)sz > (uint64_t)INT32_MAX) {
    fclose(in);
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(in, 0, SEEK_SET) != 0) {
    fclose(in);
    return moonbit_make_bytes(0, 0);
  }
  data = malloc((size_t)sz + 1);
  if (data == NULL) {
    fclose(in);
    return moonbit_make_bytes(0, 0);
  }
  if (sz > 0 && fread(data, 1, (size_t)sz, in) != (size_t)sz) {
    free(data);
    fclose(in);
    return moonbit_make_bytes(0, 0);
  }
  fclose(in);
  out = copy_bytes(data, (int32_t)sz);
  free(data);
  return out;
}

int64_t jni_now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

moonbit_string_t jni_getenv(moonbit_string_t key) {
  char *name;
  const char *value;
  int32_t n;
  int32_t i;
  moonbit_string_t out;
  name = narrow(key);
  if (name == NULL) {
    return moonbit_make_string(0, 0);
  }
  value = getenv(name);
  free(name);
  if (value == NULL) {
    return moonbit_make_string(0, 0);
  }
  n = (int32_t)strlen(value);
  out = moonbit_make_string(n, 0);
  for (i = 0; i < n; i++) {
    out[i] = (uint16_t)(uint8_t)value[i];
  }
  return out;
}

static void fp_mix(uint64_t *hash, const void *data, size_t n) {
  const unsigned char *p = data;
  size_t i;
  for (i = 0; i < n; i++) {
    *hash ^= p[i];
    *hash *= 1099511628211ull;
  }
}

typedef struct {
  char **items;
  int count;
  int cap;
} fp_list_t;

static void fp_push(fp_list_t *list, char *path) {
  if (list->count == list->cap) {
    int cap = list->cap == 0 ? 64 : list->cap * 2;
    char **next = realloc(list->items, (size_t)cap * sizeof(char *));
    if (next == NULL) {
      free(path);
      return;
    }
    list->items = next;
    list->cap = cap;
  }
  list->items[list->count++] = path;
}

static int fp_cmp(const void *a, const void *b) {
  return strcmp(*(char *const *)a, *(char *const *)b);
}

static void fp_collect(fp_list_t *list, const char *dir) {
  DIR *handle;
  struct dirent *ent;
  handle = opendir(dir);
  if (handle == NULL) {
    return;
  }
  while ((ent = readdir(handle)) != NULL) {
    char path[4096];
    struct stat st;
    size_t n;
    if (ent->d_name[0] == '.') {
      continue;
    }
    snprintf(path, sizeof(path), "%s/%s", dir, ent->d_name);
    if (stat(path, &st) != 0) {
      continue;
    }
    if (S_ISDIR(st.st_mode)) {
      fp_collect(list, path);
    } else {
      n = strlen(ent->d_name);
      if (n >= 5 && strcmp(ent->d_name + n - 5, ".java") == 0) {
        char *dup = strdup(path);
        if (dup != NULL) {
          fp_push(list, dup);
        }
      }
    }
  }
  closedir(handle);
}

static void fp_hash_file(uint64_t *hash, const char *root, const char *path) {
  struct stat st;
  const char *rel = path;
  uint64_t size;
  uint64_t mtime;
  size_t root_n;
  if (stat(path, &st) != 0) {
    return;
  }
  root_n = strlen(root);
  if (strncmp(path, root, root_n) == 0) {
    rel = path + root_n;
  }
  fp_mix(hash, rel, strlen(rel));
  size = (uint64_t)st.st_size;
  mtime = (uint64_t)st.st_mtime;
  fp_mix(hash, &size, sizeof(size));
  fp_mix(hash, &mtime, sizeof(mtime));
}

moonbit_string_t jni_sources_fp(moonbit_string_t root) {
  char *path;
  uint64_t hash;
  char hex[17];
  int i;
  fp_list_t list;
  path = narrow(root);
  hash = 14695981039346656037ull;
  list.items = NULL;
  list.count = 0;
  list.cap = 0;
  if (path != NULL) {
    fp_collect(&list, path);
    if (list.count > 1) {
      qsort(list.items, (size_t)list.count, sizeof(char *), fp_cmp);
    }
    for (i = 0; i < list.count; i++) {
      fp_hash_file(&hash, path, list.items[i]);
      free(list.items[i]);
    }
    free(list.items);
    free(path);
  }
  for (i = 15; i >= 0; i--) {
    hex[i] = "0123456789abcdef"[hash & 15];
    hash >>= 4;
  }
  hex[16] = '\0';
  {
    moonbit_string_t out = moonbit_make_string(16, 0);
    for (i = 0; i < 16; i++) {
      out[i] = (uint16_t)(unsigned char)hex[i];
    }
    return out;
  }
}

int jni_cpu_count(void) {
  long n = sysconf(_SC_NPROCESSORS_ONLN);
  if (n < 1) {
    return 1;
  }
  if (n > 32) {
    return 32;
  }
  return (int)n;
}

int jni_fork(void) {
  fflush(stdout);
  fflush(stderr);
  return fork();
}

int jni_waitpid(int pid) {
  int st = 0;
  if (waitpid((pid_t)pid, &st, 0) < 0) {
    return 1;
  }
  if (WIFEXITED(st)) {
    return WEXITSTATUS(st);
  }
  return 1;
}

void jni_exit_now(int code) {
  fflush(stdout);
  fflush(stderr);
  _exit(code);
}

static void jni_write_bytes_if_changed(const char *name, const unsigned char *buf, size_t n) {
  struct stat st;
  FILE *out;
  if (stat(name, &st) == 0 && S_ISREG(st.st_mode) && (size_t)st.st_size == n) {
    if (n == 0) {
      return;
    }
    FILE *in = fopen(name, "rb");
    if (in != NULL) {
      unsigned char *cur = (unsigned char *)malloc(n);
      if (cur != NULL) {
        size_t got = fread(cur, 1, n, in);
        fclose(in);
        int same = (got == n && memcmp(cur, buf, n) == 0);
        free(cur);
        if (same) {
          return;
        }
      } else {
        fclose(in);
      }
    }
  }
  out = fopen(name, "wb");
  if (out == NULL) {
    return;
  }
  if (n > 0) {
    fwrite(buf, 1, n, out);
  }
  fclose(out);
}

void jni_write_file(moonbit_string_t path, moonbit_bytes_t data) {
  char *name;
  int32_t n;
  if (path == NULL || data == NULL) {
    return;
  }
  name = narrow(path);
  if (name == NULL) {
    return;
  }
  n = Moonbit_array_length(data);
  jni_write_bytes_if_changed(name, (const unsigned char *)data, n > 0 ? (size_t)n : 0);
  free(name);
}

void jni_write_text(moonbit_string_t path, moonbit_string_t text) {
  char *name;
  int32_t n;
  int32_t i;
  uint32_t cp;
  unsigned char *buf;
  size_t len = 0;
  if (path == NULL || text == NULL) {
    return;
  }
  name = narrow(path);
  if (name == NULL) {
    return;
  }
  n = Moonbit_array_length(text);
  buf = (unsigned char *)malloc((size_t)(n > 0 ? n : 1) * 4);
  if (buf == NULL) {
    free(name);
    return;
  }
  for (i = 0; i < n; i++) {
    cp = text[i];
    if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < n) {
      uint32_t lo = text[i + 1];
      if (lo >= 0xDC00 && lo <= 0xDFFF) {
        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
        i += 1;
      }
    }
    if (cp < 0x80) {
      buf[len++] = (unsigned char)cp;
    } else if (cp < 0x800) {
      buf[len++] = (unsigned char)(0xC0 | (cp >> 6));
      buf[len++] = (unsigned char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
      buf[len++] = (unsigned char)(0xE0 | (cp >> 12));
      buf[len++] = (unsigned char)(0x80 | ((cp >> 6) & 0x3F));
      buf[len++] = (unsigned char)(0x80 | (cp & 0x3F));
    } else {
      buf[len++] = (unsigned char)(0xF0 | (cp >> 18));
      buf[len++] = (unsigned char)(0x80 | ((cp >> 12) & 0x3F));
      buf[len++] = (unsigned char)(0x80 | ((cp >> 6) & 0x3F));
      buf[len++] = (unsigned char)(0x80 | (cp & 0x3F));
    }
  }
  jni_write_bytes_if_changed(name, buf, len);
  free(buf);
  free(name);
}

int32_t jni_mkdir(moonbit_string_t path) {
  char *name = narrow(path);
  int rc;
  if (name == NULL) {
    return -1;
  }
  rc = mkdir(name, 0755);
  free(name);
  if (rc == 0 || errno == EEXIST) {
    return 0;
  }
  return -1;
}

/* Case-insensitive volumes (default macOS APFS) resolve a path whose casing
 * differs from the directory entry, so a symlink target spelled with the
 * wrong case works locally but dangles on case-sensitive Linux. Rewrite each
 * component of a relative target to the exact on-disk entry name. */
static void jni_exact_case_target(const char *linkpath, char *target) {
  char dir[4096];
  char *slash;
  char *comp;
  char *next;
  if (target[0] == '/' || target[0] == '\0') {
    return;
  }
  slash = strrchr(linkpath, '/');
  if (slash == NULL) {
    strcpy(dir, ".");
  } else if ((size_t)(slash - linkpath) >= sizeof(dir)) {
    return;
  } else if (slash == linkpath) {
    strcpy(dir, "/");
  } else {
    memcpy(dir, linkpath, (size_t)(slash - linkpath));
    dir[slash - linkpath] = '\0';
  }
  comp = target;
  while (comp != NULL && *comp != '\0') {
    size_t len;
    int exact = 0;
    char *match = NULL;
    int matches = 0;
    DIR *d;
    struct dirent *ent;
    next = strchr(comp, '/');
    len = next == NULL ? strlen(comp) : (size_t)(next - comp);
    if (len == 0 || (len == 1 && comp[0] == '.') ||
        (len == 2 && comp[0] == '.' && comp[1] == '.')) {
      /* keep "." / ".." and descend below */
    } else {
      d = opendir(dir);
      if (d != NULL) {
        while ((ent = readdir(d)) != NULL) {
          if (strlen(ent->d_name) != len) {
            continue;
          }
          if (strncmp(ent->d_name, comp, len) == 0) {
            exact = 1;
            break;
          }
          if (strncasecmp(ent->d_name, comp, len) == 0) {
            matches++;
            if (match == NULL) {
              match = strdup(ent->d_name);
            }
          }
        }
        closedir(d);
      }
      if (!exact && matches == 1 && match != NULL) {
        memcpy(comp, match, len);
      }
    }
    free(match);
    if (next == NULL) {
      break;
    }
    {
      size_t dl = strlen(dir);
      if (dl + 1 + len + 1 >= sizeof(dir)) {
        return;
      }
      if (!(dl == 1 && dir[0] == '/')) {
        dir[dl++] = '/';
      }
      memcpy(dir + dl, comp, len);
      dir[dl + len] = '\0';
    }
    comp = next + 1;
  }
}

int32_t jni_symlink(moonbit_string_t target, moonbit_string_t linkpath) {
  char *to = narrow(target);
  char *from = narrow(linkpath);
  char buf[4096];
  ssize_t got;
  int rc;
  if (to == NULL || from == NULL) {
    free(to);
    free(from);
    return -1;
  }
  jni_exact_case_target(from, to);
  got = readlink(from, buf, sizeof(buf) - 1);
  if (got >= 0) {
    buf[got] = '\0';
    if (strcmp(buf, to) == 0) {
      free(to);
      free(from);
      return 0;
    }
  }
  unlink(from);
  rc = symlink(to, from);
  free(to);
  free(from);
  return rc;
}

moonbit_string_t jni_file_fp(moonbit_string_t path) {
  char *name = narrow(path);
  FILE *in;
  uint64_t hash = 14695981039346656037ull;
  int c;
  char hex[17];
  int i;
  moonbit_string_t out;
  if (name == NULL) {
    return moonbit_make_string(0, 0);
  }
  in = fopen(name, "rb");
  free(name);
  if (in == NULL) {
    return moonbit_make_string(0, 0);
  }
  while ((c = fgetc(in)) != EOF) {
    hash ^= (uint64_t)(unsigned char)c;
    hash *= 1099511628211ull;
  }
  fclose(in);
  for (i = 15; i >= 0; i--) {
    int nibble = (int)(hash & 0xfu);
    hex[i] = (char)(nibble < 10 ? '0' + nibble : 'a' + nibble - 10);
    hash >>= 4;
  }
  out = moonbit_make_string(16, 0);
  for (i = 0; i < 16; i++) {
    out[i] = (uint16_t)(unsigned char)hex[i];
  }
  return out;
}

static int skip_sdk_dir(const char *name) {
  return name[0] == '.' || strcmp(name, "generated") == 0 || strcmp(name, "examples") == 0 ||
         strcmp(name, "scripts") == 0 || strcmp(name, "out") == 0 || strcmp(name, "_build") == 0 ||
         strcmp(name, "_cache") == 0 || strncmp(name, "Jni", 3) == 0;
}

static int is_generated_mbt(const char *name) {
  size_t n = strlen(name);
  return n >= 14 && strcmp(name + n - 14, ".generated.mbt") == 0;
}

/* One lexicographically first *.generated.mbt per SDK package directory. */
moonbit_string_t jni_list_generated_mbt(void) {
  DIR *root = opendir(".");
  char *paths[512];
  int n = 0;
  int i;
  struct dirent *ent;
  size_t total = 0;
  char *buf;
  size_t o = 0;
  moonbit_string_t out;
  if (root == NULL) {
    return moonbit_make_string(0, 0);
  }
  while ((ent = readdir(root)) != NULL && n < 512) {
    DIR *pkg;
    struct dirent *file;
    char best[256];
    struct stat st;
    char path[512];
    best[0] = '\0';
    if (skip_sdk_dir(ent->d_name)) {
      continue;
    }
    if (stat(ent->d_name, &st) != 0 || !S_ISDIR(st.st_mode)) {
      continue;
    }
    pkg = opendir(ent->d_name);
    if (pkg == NULL) {
      continue;
    }
    while ((file = readdir(pkg)) != NULL) {
      if (!is_generated_mbt(file->d_name)) {
        continue;
      }
      if (best[0] == '\0' || strcmp(file->d_name, best) < 0) {
        snprintf(best, sizeof best, "%s", file->d_name);
      }
    }
    closedir(pkg);
    if (best[0] == '\0') {
      continue;
    }
    snprintf(path, sizeof path, "%s/%s", ent->d_name, best);
    paths[n] = strdup(path);
    if (paths[n] != NULL) {
      total += strlen(paths[n]) + 1;
      n++;
    }
  }
  closedir(root);
  if (n > 1) {
    qsort(paths, (size_t)n, sizeof(char *), fp_cmp);
  }
  buf = (char *)malloc(total + 1);
  if (buf == NULL) {
    for (i = 0; i < n; i++) {
      free(paths[i]);
    }
    return moonbit_make_string(0, 0);
  }
  for (i = 0; i < n; i++) {
    size_t len = strlen(paths[i]);
    memcpy(buf + o, paths[i], len);
    o += len;
    buf[o++] = '\n';
    free(paths[i]);
  }
  buf[o] = '\0';
  out = moonbit_make_string((int32_t)o, 0);
  for (i = 0; i < (int)o; i++) {
    out[i] = (uint16_t)(unsigned char)buf[i];
  }
  free(buf);
  return out;
}

static int is_hand_mbt(const char *name) {
  size_t n = strlen(name);
  if (n <= 4 || strcmp(name + n - 4, ".mbt") != 0) {
    return 0;
  }
  if (is_generated_mbt(name)) {
    return 0;
  }
  if (n >= 9 && strcmp(name + n - 9, "_test.mbt") == 0) {
    return 0;
  }
  if (n >= 11 && strcmp(name + n - 11, "_wbtest.mbt") == 0) {
    return 0;
  }
  return 1;
}

/* Sorted newline-separated list of hand-written *.mbt filenames inside dir. */
moonbit_string_t jni_list_hand_mbt(moonbit_string_t dir) {
  char *dpath = narrow(dir);
  DIR *pkg;
  char **names = NULL;
  int n = 0;
  int cap = 0;
  struct dirent *ent;
  size_t total = 0;
  char *buf;
  size_t o = 0;
  moonbit_string_t out;
  int i;
  if (dpath == NULL) {
    return moonbit_make_string(0, 0);
  }
  pkg = opendir(dpath);
  free(dpath);
  if (pkg == NULL) {
    return moonbit_make_string(0, 0);
  }
  while ((ent = readdir(pkg)) != NULL) {
    if (!is_hand_mbt(ent->d_name)) {
      continue;
    }
    if (n == cap) {
      int next_cap = cap == 0 ? 16 : cap * 2;
      char **next = (char **)realloc(names, (size_t)next_cap * sizeof(char *));
      if (next == NULL) {
        for (i = 0; i < n; i++) {
          free(names[i]);
        }
        free(names);
        closedir(pkg);
        return moonbit_make_string(0, 0);
      }
      names = next;
      cap = next_cap;
    }
    names[n] = strdup(ent->d_name);
    if (names[n] == NULL) {
      for (i = 0; i < n; i++) {
        free(names[i]);
      }
      free(names);
      closedir(pkg);
      return moonbit_make_string(0, 0);
    }
    total += strlen(names[n]) + 1;
    n++;
  }
  closedir(pkg);
  if (n == 0) {
    free(names);
    return moonbit_make_string(0, 0);
  }
  if (n > 1) {
    qsort(names, (size_t)n, sizeof(char *), fp_cmp);
  }
  buf = (char *)malloc(total + 1);
  if (buf == NULL) {
    for (i = 0; i < n; i++) {
      free(names[i]);
    }
    free(names);
    return moonbit_make_string(0, 0);
  }
  for (i = 0; i < n; i++) {
    size_t len = strlen(names[i]);
    memcpy(buf + o, names[i], len);
    o += len;
    buf[o++] = '\n';
    free(names[i]);
  }
  free(names);
  buf[o] = '\0';
  out = moonbit_make_string((int32_t)o, 0);
  for (i = 0; i < (int)o; i++) {
    out[i] = (uint16_t)(unsigned char)buf[i];
  }
  free(buf);
  return out;
}
