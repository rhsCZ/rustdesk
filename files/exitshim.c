/* experiment: in "rustdesk --cm" exit() called by a library ends the process without running exit handlers */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>
__attribute__((noreturn)) void exit(int c) {
    char b[256] = {0}; int f = open("/proc/self/cmdline", O_RDONLY); long n = f >= 0 ? read(f, b, 255) : 0; if (f >= 0) close(f);
    for (long i = 0; i < n; i++) if (!b[i]) b[i] = ' ';
    if (strstr(b, "rustdesk --cm")) { (void)!write(2, "shim: _exit\n", 12); _exit(c); }
    void (*r)(int) __attribute__((noreturn)) = (void (*)(int) __attribute__((noreturn)))dlsym(RTLD_NEXT, "exit"); r(c);
}
