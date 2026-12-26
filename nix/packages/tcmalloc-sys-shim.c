#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <string.h>
#include <sys/syscall.h>

static const char *target_path = "/sys/devices/system/cpu/possible";
static const char *stub_path = "tcmalloc-sys-cpu-possible";

static int (*real_openat)(int, const char *, int, ...);
static long (*real_syscall)(long, ...);

/* Serve the stub only when the real file is missing, so the shim is a
 * passthrough everywhere else. */
static int maybe_stub(int dirfd, const char *path, int flags, int mode, int rc) {
    if (rc >= 0 || errno != ENOENT || strcmp(path, target_path) != 0) return rc;
    return real_openat(dirfd, stub_path, flags, mode);
}

int openat(int dirfd, const char *path, int flags, ...) {
    va_list ap;
    mode_t mode = 0;
    if (!real_openat) real_openat = dlsym(RTLD_NEXT, "openat");
    va_start(ap, flags);
    mode = va_arg(ap, int);
    va_end(ap);
    return maybe_stub(dirfd, path, flags, mode, real_openat(dirfd, path, flags, mode));
}

int open(const char *path, int flags, ...) {
    va_list ap;
    mode_t mode = 0;
    va_start(ap, flags);
    mode = va_arg(ap, int);
    va_end(ap);
    return maybe_stub(AT_FDCWD, path, flags, mode, openat(AT_FDCWD, path, flags, mode));
}

long syscall(long number, ...) {
    long args[6];
    va_list ap;
    int i;
    if (!real_syscall) real_syscall = dlsym(RTLD_NEXT, "syscall");
    va_start(ap, number);
    for (i = 0; i < 6; i++) args[i] = va_arg(ap, long);
    va_end(ap);
    if (number == SYS_openat && args[1] != 0) {
        return maybe_stub((int) args[0], (const char *) args[1], (int) args[2],
                          (int) args[3],
                          real_openat((int) args[0], (const char *) args[1],
                                      (int) args[2], (mode_t) args[3]));
    }
    return real_syscall(number, args[0], args[1], args[2], args[3], args[4], args[5]);
}
