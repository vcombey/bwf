#include <time.h>

static Term bwf_monotonic_us(Env env, Term *fields, IoWork *work) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (Term)((uint64_t)now.tv_sec * 1000000 + (uint64_t)now.tv_nsec / 1000);
}

static void __attribute__((constructor)) bwf_clock_register(void) {
  io_eff(CID(microseconds), bwf_monotonic_us);
}
