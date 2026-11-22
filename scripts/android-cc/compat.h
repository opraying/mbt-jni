/* Force-included by scripts/android-cc/cc when ANDROID_MIN_API < 28.
 * MoonBit's native runtime (lib/runtime/env.c) seeds its RNG with
 * getentropy, which bionic only has from API 28. JniRuntime/runtime.c
 * defines this hidden replacement, so the .so loads on Android 8 / 8.1. */
#if defined(__ANDROID__) && __ANDROID_API__ < 28
#include <stddef.h>
__attribute__((visibility("hidden"))) int getentropy(void *buffer, size_t length);
#endif
