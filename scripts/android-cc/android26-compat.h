#ifndef MBT_ANDROID26_COMPAT_H
#define MBT_ANDROID26_COMPAT_H

#if defined(__ANDROID__) && (__ANDROID_API__ < 28)

#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/random.h>
#include <sys/syscall.h>
#include <unistd.h>

static inline int mbt_android26_getentropy(void *buf, size_t buflen) {
  if (buflen > 256) {
    errno = EIO;
    return -1;
  }
  uint8_t *p = (uint8_t *)buf;
  size_t rem = buflen;
#ifdef __NR_getrandom
  while (rem > 0) {
    long n = syscall(__NR_getrandom, p, rem, 0);
    if (n > 0) {
      p += (size_t)n;
      rem -= (size_t)n;
      continue;
    }
    if (n == 0) {
      errno = EIO;
      return -1;
    }
    if (errno == EINTR) {
      continue;
    }
    if (errno == ENOSYS || errno == EPERM) {
      break;
    }
    return -1;
  }
#endif
  if (rem > 0) {
    int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
      return -1;
    }
    while (rem > 0) {
      ssize_t r = read(fd, p, rem);
      if (r > 0) {
        p += (size_t)r;
        rem -= (size_t)r;
        continue;
      }
      if (r == 0) {
        close(fd);
        errno = EIO;
        return -1;
      }
      if (errno == EINTR) {
        continue;
      }
      int saved_errno = errno;
      close(fd);
      errno = saved_errno;
      return -1;
    }
    close(fd);
  }
  return 0;
}

#define getentropy mbt_android26_getentropy

#endif /* defined(__ANDROID__) && (__ANDROID_API__ < 28) */

#endif /* MBT_ANDROID26_COMPAT_H */
