#include <unistd.h>

/* Host and device. The notes example sleeps on the async thread. */
void notes_sleep_ms(int ms) {
  if (ms > 0) {
    usleep((useconds_t)ms * 1000);
  }
}
