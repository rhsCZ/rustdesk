/* experiment: every open of a card node in this process gives DRM master back at once */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdarg.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
static int drop(const char *p, int fd) {
    if (fd >= 0 && p && !strncmp(p, "/dev/dri/card", 13) && ioctl(fd, 0x641f, 0) == 0) { (void)!write(2, "shim: dropped master\n", 21); }
    return fd;
}
#define W(name) int name(const char *p, int f, ...) { va_list a; va_start(a, f); int m = (f & (O_CREAT | __O_TMPFILE)) ? va_arg(a, int) : 0; va_end(a); \
    static int (*r)(const char *, int, ...); if (!r) r = dlsym(RTLD_NEXT, #name); return drop(p, r(p, f, m)); }
W(open)
W(open64)
