#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "moonbit.h"

#ifdef __ANDROID__
#include "runtime.h"
#else
#define JNI_GIL_RELEASE_SCOPE ((void)0)
#endif

#define JNI_BYTE_OP_COPY 0
#define JNI_BYTE_OP_XOR 1
#define JNI_BYTE_OP_ADD_CLAMP 2
#define JNI_BYTE_OP_INVERT 3
#define JNI_BYTE_OP_RGBA_TO_BGRA 4
#define JNI_BYTE_OP_RGBA_PREMULTIPLY 5
#define JNI_BYTE_OP_RGBA_UNPREMULTIPLY 6
#define JNI_BYTE_OP_RGBA_LUMA_GRAY 7
#define JNI_BYTE_OP_RGBA_ALPHA_SCALE 8
#define JNI_BYTE_OP_FILL 9

#define JNI_F32_OP_SCALE_BIAS 0
#define JNI_F32_OP_CLAMP 1
#define JNI_F32_OP_ABS 2
#define JNI_F32_OP_SOFT_CLIP_TANH 3
#define JNI_F32_OP_MIX_ADD 4

#define JNI_JOB_KIND_BYTES 1
#define JNI_JOB_KIND_F32 2
#define JNI_JOB_KIND_CHECKSUM 3

#define JNI_MAX_POOL_WORKERS 16

typedef struct {
  int32_t kind;
  int32_t op;
  int32_t param0;
  int32_t total_items;
  int32_t chunk_size;
  const uint8_t *src_u8;
  uint8_t *dst_u8;
  const float *src_f32;
  float *dst_f32;
  float f_scale;
  float f_bias;
  uint32_t *chunk_hashes;
  int32_t n_chunks;
} jni_pool_job_t;

typedef struct {
  pthread_t *threads;
  int32_t num_workers;
  int32_t num_bg;
  pthread_mutex_t submit_lock;
  pthread_mutex_t lock;
  pthread_cond_t wake_workers;
  pthread_cond_t wake_caller;
  uint64_t job_gen;
  int32_t shutdown;
  int32_t active_workers;
  int64_t jobs_completed;
  _Atomic int32_t next_item;
  _Atomic int32_t workers_used;
  jni_pool_job_t job;
} jni_worker_pool_t;

static pthread_once_t g_default_pool_once = PTHREAD_ONCE_INIT;
static jni_worker_pool_t *g_default_pool = NULL;

int32_t jni_pool_hardware_concurrency(void) {
  long n = sysconf(_SC_NPROCESSORS_ONLN);
  if (n < 1L) {
    return 1;
  }
  if (n > 64L) {
    return 64;
  }
  return (int32_t)n;
}

static int is_pixel_byte_op(int32_t op) {
  return op >= JNI_BYTE_OP_RGBA_TO_BGRA && op <= JNI_BYTE_OP_RGBA_ALPHA_SCALE;
}

static int is_valid_byte_op(int32_t op) {
  return op >= JNI_BYTE_OP_COPY && op <= JNI_BYTE_OP_FILL;
}

static int is_valid_f32_op(int32_t op) {
  return op >= JNI_F32_OP_SCALE_BIAS && op <= JNI_F32_OP_MIX_ADD;
}

static void exec_bytes_range(const jni_pool_job_t *job, int32_t start,
                             int32_t end) {
  const uint8_t *src = job->src_u8;
  uint8_t *dst = job->dst_u8;
  int32_t len = end - start;
  int32_t i;
  uint8_t p8 = (uint8_t)(job->param0 & 0xFF);
  if (len <= 0) {
    return;
  }
  switch (job->op) {
  case JNI_BYTE_OP_COPY:
    if (src != dst) {
      memcpy(dst + start, src + start, (size_t)len);
    }
    break;
  case JNI_BYTE_OP_XOR:
    for (i = start; i < end; i++) {
      dst[i] = (uint8_t)(src[i] ^ p8);
    }
    break;
  case JNI_BYTE_OP_ADD_CLAMP: {
    int32_t delta = job->param0;
    for (i = start; i < end; i++) {
      int32_t v = (int32_t)src[i] + delta;
      if (v < 0) {
        v = 0;
      } else if (v > 255) {
        v = 255;
      }
      dst[i] = (uint8_t)v;
    }
    break;
  }
  case JNI_BYTE_OP_INVERT:
    for (i = start; i < end; i++) {
      dst[i] = (uint8_t)(255U - src[i]);
    }
    break;
  case JNI_BYTE_OP_RGBA_TO_BGRA:
    for (i = start; i + 3 < end; i += 4) {
      uint8_t r = src[i];
      uint8_t g = src[i + 1];
      uint8_t b = src[i + 2];
      uint8_t a = src[i + 3];
      dst[i] = b;
      dst[i + 1] = g;
      dst[i + 2] = r;
      dst[i + 3] = a;
    }
    break;
  case JNI_BYTE_OP_RGBA_PREMULTIPLY:
    for (i = start; i + 3 < end; i += 4) {
      uint32_t a = src[i + 3];
      if (a == 255U) {
        if (src != dst) {
          memcpy(dst + i, src + i, 4U);
        }
      } else if (a == 0U) {
        dst[i] = 0;
        dst[i + 1] = 0;
        dst[i + 2] = 0;
        dst[i + 3] = 0;
      } else {
        dst[i] = (uint8_t)((src[i] * a + 127U) / 255U);
        dst[i + 1] = (uint8_t)((src[i + 1] * a + 127U) / 255U);
        dst[i + 2] = (uint8_t)((src[i + 2] * a + 127U) / 255U);
        dst[i + 3] = (uint8_t)a;
      }
    }
    break;
  case JNI_BYTE_OP_RGBA_UNPREMULTIPLY:
    for (i = start; i + 3 < end; i += 4) {
      uint32_t a = src[i + 3];
      if (a == 255U || a == 0U) {
        if (src != dst) {
          memcpy(dst + i, src + i, 4U);
        }
      } else {
        uint32_t r = (src[i] * 255U + a / 2U) / a;
        uint32_t g = (src[i + 1] * 255U + a / 2U) / a;
        uint32_t b = (src[i + 2] * 255U + a / 2U) / a;
        dst[i] = (uint8_t)(r > 255U ? 255U : r);
        dst[i + 1] = (uint8_t)(g > 255U ? 255U : g);
        dst[i + 2] = (uint8_t)(b > 255U ? 255U : b);
        dst[i + 3] = (uint8_t)a;
      }
    }
    break;
  case JNI_BYTE_OP_RGBA_LUMA_GRAY:
    for (i = start; i + 3 < end; i += 4) {
      uint32_t luma =
          (54U * src[i] + 183U * src[i + 1] + 19U * src[i + 2] + 128U) >> 8U;
      if (luma > 255U) {
        luma = 255U;
      }
      dst[i] = (uint8_t)luma;
      dst[i + 1] = (uint8_t)luma;
      dst[i + 2] = (uint8_t)luma;
      dst[i + 3] = src[i + 3];
    }
    break;
  case JNI_BYTE_OP_RGBA_ALPHA_SCALE: {
    int32_t scale = job->param0;
    if (scale < 0) {
      scale = 0;
    } else if (scale > 255) {
      scale = 255;
    }
    for (i = start; i + 3 < end; i += 4) {
      uint32_t r = src[i];
      uint32_t g = src[i + 1];
      uint32_t b = src[i + 2];
      uint32_t a = (src[i + 3] * (uint32_t)scale + 127U) / 255U;
      dst[i] = (uint8_t)r;
      dst[i + 1] = (uint8_t)g;
      dst[i + 2] = (uint8_t)b;
      dst[i + 3] = (uint8_t)a;
    }
    break;
  }
  case JNI_BYTE_OP_FILL:
    memset(dst + start, (int)p8, (size_t)len);
    break;
  default:
    break;
  }
}

static void exec_f32_range(const jni_pool_job_t *job, int32_t start,
                           int32_t end) {
  const float *src = job->src_f32;
  float *dst = job->dst_f32;
  float scale = job->f_scale;
  float bias = job->f_bias;
  int32_t i;
  switch (job->op) {
  case JNI_F32_OP_SCALE_BIAS:
    for (i = start; i < end; i++) {
      dst[i] = src[i] * scale + bias;
    }
    break;
  case JNI_F32_OP_CLAMP: {
    float lo = scale;
    float hi = bias;
    if (lo > hi) {
      float tmp = lo;
      lo = hi;
      hi = tmp;
    }
    for (i = start; i < end; i++) {
      float v = src[i];
      if (v < lo) {
        v = lo;
      } else if (v > hi) {
        v = hi;
      }
      dst[i] = v;
    }
    break;
  }
  case JNI_F32_OP_ABS:
    for (i = start; i < end; i++) {
      float v = src[i];
      dst[i] = v < 0.0f ? -v : v;
    }
    break;
  case JNI_F32_OP_SOFT_CLIP_TANH:
    for (i = start; i < end; i++) {
      float x = src[i] * scale + bias;
      if (x <= -3.0f) {
        dst[i] = -1.0f;
      } else if (x >= 3.0f) {
        dst[i] = 1.0f;
      } else {
        float x2 = x * x;
        dst[i] = x * (27.0f + x2) / (27.0f + 9.0f * x2);
      }
    }
    break;
  case JNI_F32_OP_MIX_ADD:
    for (i = start; i < end; i++) {
      dst[i] += src[i] * scale;
    }
    break;
  default:
    break;
  }
}

static uint32_t fnv1a_range(const uint8_t *data, int32_t start, int32_t end) {
  uint32_t h = 2166136261U;
  int32_t i;
  for (i = start; i < end; i++) {
    h ^= (uint32_t)data[i];
    h *= 16777619U;
  }
  return h;
}

static void run_pool_work(jni_worker_pool_t *pool) {
  const jni_pool_job_t *job = &pool->job;
  int32_t did_work = 0;
  if (job->kind == JNI_JOB_KIND_CHECKSUM) {
    int32_t n_chunks = job->n_chunks;
    int32_t chunk_sz = job->chunk_size;
    int32_t total = job->total_items;
    for (;;) {
      int32_t idx =
          atomic_fetch_add_explicit(&pool->next_item, 1, memory_order_relaxed);
      int32_t start;
      int32_t end;
      if (idx >= n_chunks) {
        break;
      }
      did_work = 1;
      start = idx * chunk_sz;
      end = start + chunk_sz;
      if (end > total) {
        end = total;
      }
      job->chunk_hashes[idx] = fnv1a_range(job->src_u8, start, end);
    }
  } else {
    int32_t total = job->total_items;
    int32_t chunk_sz = job->chunk_size;
    for (;;) {
      int32_t start = atomic_fetch_add_explicit(&pool->next_item, chunk_sz,
                                                memory_order_relaxed);
      int32_t end;
      if (start >= total) {
        break;
      }
      did_work = 1;
      end = start + chunk_sz;
      if (end > total) {
        end = total;
      }
      if (job->kind == JNI_JOB_KIND_BYTES) {
        exec_bytes_range(job, start, end);
      } else if (job->kind == JNI_JOB_KIND_F32) {
        exec_f32_range(job, start, end);
      }
    }
  }
  if (did_work) {
    atomic_fetch_add_explicit(&pool->workers_used, 1, memory_order_relaxed);
  }
}

static void *worker_thread_main(void *arg) {
  jni_worker_pool_t *pool = (jni_worker_pool_t *)arg;
  uint64_t seen_gen = 0ULL;
  pthread_mutex_lock(&pool->lock);
  for (;;) {
    while (!pool->shutdown && pool->job_gen == seen_gen) {
      pthread_cond_wait(&pool->wake_workers, &pool->lock);
    }
    if (pool->shutdown) {
      pthread_mutex_unlock(&pool->lock);
      return NULL;
    }
    seen_gen = pool->job_gen;
    pthread_mutex_unlock(&pool->lock);

    run_pool_work(pool);

    pthread_mutex_lock(&pool->lock);
    pool->active_workers -= 1;
    if (pool->active_workers == 0) {
      pthread_cond_signal(&pool->wake_caller);
    }
  }
}

static jni_worker_pool_t *pool_create_internal(int32_t worker_count) {
  int32_t n = worker_count;
  int32_t bg;
  int32_t i;
  jni_worker_pool_t *pool;
  if (n <= 0) {
    n = jni_pool_hardware_concurrency();
    if (n > JNI_MAX_POOL_WORKERS) {
      n = JNI_MAX_POOL_WORKERS;
    }
  } else if (n > 64) {
    n = 64;
  }
  if (n < 1) {
    n = 1;
  }
  pool = (jni_worker_pool_t *)calloc(1, sizeof(jni_worker_pool_t));
  if (pool == NULL) {
    return NULL;
  }
  pool->num_workers = n;
  bg = n - 1;
  pool->num_bg = bg;
  atomic_init(&pool->next_item, 0);
  atomic_init(&pool->workers_used, 0);
  if (pthread_mutex_init(&pool->submit_lock, NULL) != 0) {
    free(pool);
    return NULL;
  }
  if (pthread_mutex_init(&pool->lock, NULL) != 0) {
    pthread_mutex_destroy(&pool->submit_lock);
    free(pool);
    return NULL;
  }
  if (pthread_cond_init(&pool->wake_workers, NULL) != 0) {
    pthread_mutex_destroy(&pool->lock);
    pthread_mutex_destroy(&pool->submit_lock);
    free(pool);
    return NULL;
  }
  if (pthread_cond_init(&pool->wake_caller, NULL) != 0) {
    pthread_cond_destroy(&pool->wake_workers);
    pthread_mutex_destroy(&pool->lock);
    pthread_mutex_destroy(&pool->submit_lock);
    free(pool);
    return NULL;
  }
  if (bg > 0) {
    pool->threads = (pthread_t *)calloc((size_t)bg, sizeof(pthread_t));
    if (pool->threads == NULL) {
      pthread_cond_destroy(&pool->wake_caller);
      pthread_cond_destroy(&pool->wake_workers);
      pthread_mutex_destroy(&pool->lock);
      pthread_mutex_destroy(&pool->submit_lock);
      free(pool);
      return NULL;
    }
    for (i = 0; i < bg; i++) {
      if (pthread_create(&pool->threads[i], NULL, worker_thread_main, pool) !=
          0) {
        int32_t j;
        pthread_mutex_lock(&pool->lock);
        pool->shutdown = 1;
        pthread_cond_broadcast(&pool->wake_workers);
        pthread_mutex_unlock(&pool->lock);
        for (j = 0; j < i; j++) {
          pthread_join(pool->threads[j], NULL);
        }
        free(pool->threads);
        pthread_cond_destroy(&pool->wake_caller);
        pthread_cond_destroy(&pool->wake_workers);
        pthread_mutex_destroy(&pool->lock);
        pthread_mutex_destroy(&pool->submit_lock);
        free(pool);
        return NULL;
      }
    }
  }
  return pool;
}

static void init_default_pool(void) {
  g_default_pool = pool_create_internal(0);
}

static jni_worker_pool_t *resolve_pool(uint64_t handle) {
  if (handle != 0ULL) {
    return (jni_worker_pool_t *)(uintptr_t)handle;
  }
  pthread_once(&g_default_pool_once, init_default_pool);
  return g_default_pool;
}

uint64_t jni_pool_create(int32_t worker_count) {
  jni_worker_pool_t *pool = pool_create_internal(worker_count);
  return (uint64_t)(uintptr_t)pool;
}

void jni_pool_destroy(uint64_t handle) {
  jni_worker_pool_t *pool = (jni_worker_pool_t *)(uintptr_t)handle;
  int32_t i;
  if (pool == NULL || pool == g_default_pool) {
    return;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&pool->submit_lock);
    pthread_mutex_lock(&pool->lock);
    pool->shutdown = 1;
    pthread_cond_broadcast(&pool->wake_workers);
    pthread_mutex_unlock(&pool->lock);
    for (i = 0; i < pool->num_bg; i++) {
      pthread_join(pool->threads[i], NULL);
    }
    pthread_mutex_unlock(&pool->submit_lock);
  }
  free(pool->threads);
  pthread_cond_destroy(&pool->wake_caller);
  pthread_cond_destroy(&pool->wake_workers);
  pthread_mutex_destroy(&pool->lock);
  pthread_mutex_destroy(&pool->submit_lock);
  free(pool);
}

int32_t jni_pool_worker_count(uint64_t handle) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  return pool != NULL ? pool->num_workers : 0;
}

int64_t jni_pool_jobs_completed(uint64_t handle) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  int64_t done;
  if (pool == NULL) {
    return 0;
  }
  {
    JNI_GIL_RELEASE_SCOPE;
    pthread_mutex_lock(&pool->submit_lock);
    done = pool->jobs_completed;
    pthread_mutex_unlock(&pool->submit_lock);
  }
  return done;
}

int32_t jni_pool_last_workers_used(uint64_t handle) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  if (pool == NULL) {
    return 0;
  }
  return atomic_load_explicit(&pool->workers_used, memory_order_acquire);
}

static void dispatch_job(jni_worker_pool_t *pool, const jni_pool_job_t *job) {
  int32_t single_chunk =
      (job->kind == JNI_JOB_KIND_CHECKSUM)
          ? (job->n_chunks <= 1)
          : (job->total_items <= job->chunk_size);
  JNI_GIL_RELEASE_SCOPE;
  pthread_mutex_lock(&pool->submit_lock);
  atomic_store_explicit(&pool->next_item, 0, memory_order_relaxed);
  atomic_store_explicit(&pool->workers_used, 0, memory_order_relaxed);
  pool->job = *job;
  if (pool->num_bg == 0 || single_chunk) {
    run_pool_work(pool);
  } else {
    pthread_mutex_lock(&pool->lock);
    pool->active_workers = pool->num_bg;
    pool->job_gen += 1ULL;
    pthread_cond_broadcast(&pool->wake_workers);
    pthread_mutex_unlock(&pool->lock);

    run_pool_work(pool);

    pthread_mutex_lock(&pool->lock);
    while (pool->active_workers > 0) {
      pthread_cond_wait(&pool->wake_caller, &pool->lock);
    }
    pthread_mutex_unlock(&pool->lock);
  }
  pool->jobs_completed += 1;
  pthread_mutex_unlock(&pool->submit_lock);
}

static int32_t normalize_chunk_bytes(int32_t op, int32_t min_chunk_bytes) {
  int32_t chunk = min_chunk_bytes > 0 ? min_chunk_bytes : 4096;
  if (is_pixel_byte_op(op)) {
    chunk = ((chunk + 3) / 4) * 4;
    if (chunk < 4) {
      chunk = 4;
    }
  }
  return chunk;
}

int32_t jni_pool_parallel_for_bytes(uint64_t handle, moonbit_bytes_t src,
                                    uint8_t *dst, int32_t op, int32_t param0,
                                    int32_t byte_offset, int32_t byte_len,
                                    int32_t min_chunk_bytes) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  int32_t src_len;
  int32_t dst_len;
  jni_pool_job_t job;
  if (pool == NULL || src == NULL || dst == NULL || !is_valid_byte_op(op) ||
      byte_offset < 0 || byte_len < 0) {
    return -1;
  }
  if (is_pixel_byte_op(op) && (byte_len % 4) != 0) {
    return -1;
  }
  src_len = (int32_t)Moonbit_array_length(src);
  dst_len = (int32_t)Moonbit_array_length(dst);
  if (byte_offset > src_len || byte_len > src_len - byte_offset ||
      byte_offset > dst_len || byte_len > dst_len - byte_offset) {
    return -1;
  }
  if (byte_len == 0) {
    return 0;
  }
  memset(&job, 0, sizeof(job));
  job.kind = JNI_JOB_KIND_BYTES;
  job.op = op;
  job.param0 = param0;
  job.total_items = byte_len;
  job.chunk_size = normalize_chunk_bytes(op, min_chunk_bytes);
  job.src_u8 = src + byte_offset;
  job.dst_u8 = dst + byte_offset;
  dispatch_job(pool, &job);
  return byte_len;
}

int32_t jni_pool_parallel_for_bytes_mut(uint64_t handle, uint8_t *buf,
                                        int32_t op, int32_t param0,
                                        int32_t byte_offset, int32_t byte_len,
                                        int32_t min_chunk_bytes) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  int32_t buf_len;
  jni_pool_job_t job;
  if (pool == NULL || buf == NULL || !is_valid_byte_op(op) ||
      byte_offset < 0 || byte_len < 0) {
    return -1;
  }
  if (is_pixel_byte_op(op) && (byte_len % 4) != 0) {
    return -1;
  }
  buf_len = (int32_t)Moonbit_array_length(buf);
  if (byte_offset > buf_len || byte_len > buf_len - byte_offset) {
    return -1;
  }
  if (byte_len == 0) {
    return 0;
  }
  memset(&job, 0, sizeof(job));
  job.kind = JNI_JOB_KIND_BYTES;
  job.op = op;
  job.param0 = param0;
  job.total_items = byte_len;
  job.chunk_size = normalize_chunk_bytes(op, min_chunk_bytes);
  job.src_u8 = buf + byte_offset;
  job.dst_u8 = buf + byte_offset;
  dispatch_job(pool, &job);
  return byte_len;
}

int32_t jni_pool_parallel_for_raw_addr(uint64_t handle, uint64_t src_addr,
                                       uint64_t dst_addr, int32_t op,
                                       int32_t param0, int32_t byte_len,
                                       int32_t min_chunk_bytes) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  jni_pool_job_t job;
  if (pool == NULL || dst_addr == 0ULL || !is_valid_byte_op(op) ||
      byte_len < 0) {
    return -1;
  }
  if (op != JNI_BYTE_OP_FILL && src_addr == 0ULL) {
    return -1;
  }
  if (is_pixel_byte_op(op) && (byte_len % 4) != 0) {
    return -1;
  }
  if (byte_len == 0) {
    return 0;
  }
  memset(&job, 0, sizeof(job));
  job.kind = JNI_JOB_KIND_BYTES;
  job.op = op;
  job.param0 = param0;
  job.total_items = byte_len;
  job.chunk_size = normalize_chunk_bytes(op, min_chunk_bytes);
  job.src_u8 = (const uint8_t *)(uintptr_t)src_addr;
  job.dst_u8 = (uint8_t *)(uintptr_t)dst_addr;
  dispatch_job(pool, &job);
  return byte_len;
}

int32_t jni_pool_parallel_f32_transform(uint64_t handle, float *src, float *dst,
                                        int32_t op, float scale, float bias,
                                        int32_t offset, int32_t len,
                                        int32_t min_chunk) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  int32_t src_len;
  int32_t dst_len;
  jni_pool_job_t job;
  if (pool == NULL || src == NULL || dst == NULL || !is_valid_f32_op(op) ||
      offset < 0 || len < 0) {
    return -1;
  }
  src_len = (int32_t)Moonbit_array_length(src);
  dst_len = (int32_t)Moonbit_array_length(dst);
  if (offset > src_len || len > src_len - offset || offset > dst_len ||
      len > dst_len - offset) {
    return -1;
  }
  if (len == 0) {
    return 0;
  }
  memset(&job, 0, sizeof(job));
  job.kind = JNI_JOB_KIND_F32;
  job.op = op;
  job.f_scale = scale;
  job.f_bias = bias;
  job.total_items = len;
  job.chunk_size = min_chunk > 0 ? min_chunk : 1024;
  job.src_f32 = src + offset;
  job.dst_f32 = dst + offset;
  dispatch_job(pool, &job);
  return len;
}

uint32_t jni_pool_parallel_bytes_checksum(uint64_t handle, moonbit_bytes_t data,
                                          int32_t byte_offset, int32_t byte_len,
                                          int32_t min_chunk_bytes) {
  jni_worker_pool_t *pool = resolve_pool(handle);
  int32_t data_len;
  int32_t chunk_sz;
  int32_t n_chunks;
  uint32_t stack_hashes[64];
  uint32_t *heap_hashes = NULL;
  uint32_t *hashes = stack_hashes;
  uint32_t acc = 2166136261U;
  int32_t i;
  jni_pool_job_t job;
  if (pool == NULL || data == NULL || byte_offset < 0 || byte_len < 0) {
    return 0U;
  }
  data_len = (int32_t)Moonbit_array_length(data);
  if (byte_offset > data_len || byte_len > data_len - byte_offset) {
    return 0U;
  }
  if (byte_len == 0) {
    return acc;
  }
  chunk_sz = min_chunk_bytes > 0 ? min_chunk_bytes : 16384;
  n_chunks = (byte_len + chunk_sz - 1) / chunk_sz;
  if (n_chunks > 64) {
    heap_hashes = (uint32_t *)calloc((size_t)n_chunks, sizeof(uint32_t));
    if (heap_hashes == NULL) {
      return 0U;
    }
    hashes = heap_hashes;
  }
  memset(&job, 0, sizeof(job));
  job.kind = JNI_JOB_KIND_CHECKSUM;
  job.total_items = byte_len;
  job.chunk_size = chunk_sz;
  job.src_u8 = data + byte_offset;
  job.chunk_hashes = hashes;
  job.n_chunks = n_chunks;
  dispatch_job(pool, &job);
  for (i = 0; i < n_chunks; i++) {
    acc ^= hashes[i];
    acc *= 16777619U;
  }
  if (heap_hashes != NULL) {
    free(heap_hashes);
  }
  return acc;
}
