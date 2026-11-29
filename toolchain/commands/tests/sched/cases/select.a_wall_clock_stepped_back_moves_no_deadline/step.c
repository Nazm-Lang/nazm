
#define _GNU_SOURCE
#include <stdatomic.h>
#include <time.h>
static _Atomic long long first_ms = -1;
static long long mono_ms(void) {
    struct timespec m;
#ifdef __APPLE__
    clock_gettime(CLOCK_MONOTONIC_RAW, &m);
#else
    clock_gettime(CLOCK_MONOTONIC, &m);
#endif
    return (long long)m.tv_sec * 1000 + m.tv_nsec / 1000000;
}
static void step(clockid_t c, struct timespec *t) {
    if (c != CLOCK_REALTIME) return;
    long long now = mono_ms(), none = -1;
    atomic_compare_exchange_strong(&first_ms, &none, now);
    if (now - atomic_load(&first_ms) >= 150) t->tv_sec -= 3600;
}
#ifdef __APPLE__
static int shim(clockid_t c, struct timespec *t) { int r = clock_gettime(c, t); step(c, t); return r; }
__attribute__((used)) static struct { const void *n; const void *o; } interposers[]
    __attribute__((section("__DATA,__interpose"))) = { { (const void *)shim, (const void *)clock_gettime } };
#else
#include <dlfcn.h>
int clock_gettime(clockid_t c, struct timespec *t) {
    static int (*real)(clockid_t, struct timespec *);
    if (!real) real = (int (*)(clockid_t, struct timespec *))dlsym(RTLD_NEXT, "clock_gettime");
    int r = real(c, t);
    step(c, t);
    return r;
}
#endif
