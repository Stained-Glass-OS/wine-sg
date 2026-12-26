/* For test/cdowner-gate.sh (LD_PRELOAD): writes which program opens the file $SG_FAKE_CD to $SG_FAKE_CD.log, and
 * plays a program that gives the CD driver something else than the drive it may open: with SG_FAKE_CD_GIVE=other
 * the file $SG_FAKE_CD.other, with SG_FAKE_CD_GIVE=path the drive without any right to it (O_PATH). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int real_openat(int dir, const char *path, int flags, int mode)
{
    static int (*real)(int, const char *, int, ...);
    if (!real) real = dlsym(RTLD_NEXT, "openat");
    return real(dir, path, flags, mode);
}

static int do_open(int dir, const char *path, int flags, int mode)
{
    const char *cd = getenv("SG_FAKE_CD"), *give = getenv("SG_FAKE_CD_GIVE");
    char buffer[4096], comm[32] = "";
    int fd, len;

    if (!cd || !path || strcmp(path, cd)) return real_openat(dir, path, flags, mode);
    if ((fd = real_openat(AT_FDCWD, "/proc/self/comm", O_RDONLY | O_CLOEXEC, 0)) != -1)
    {
        if ((len = read(fd, comm, sizeof(comm) - 1)) > 0) comm[len] = 0;
        close(fd);
    }
    snprintf(buffer, sizeof(buffer), "%s.log", cd);
    if ((fd = real_openat(AT_FDCWD, buffer, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0666)) != -1)
    {
        if (write(fd, comm, strlen(comm)) < 0) { /* the gate misses the line */ }
        close(fd);
    }
    if (give && !strcmp(give, "path")) return real_openat(dir, path, O_PATH | O_CLOEXEC, 0);
    if (give && !strcmp(give, "other"))
    {
        snprintf(buffer, sizeof(buffer), "%s.other", cd);
        path = buffer;
    }
    return real_openat(dir, path, flags, mode);
}

#define MODE int mode = 0; if (flags & (O_CREAT | O_TMPFILE)) { va_list args; va_start(args, flags); mode = va_arg(args, int); va_end(args); }
int open(const char *path, int flags, ...) { MODE return do_open(AT_FDCWD, path, flags, mode); }
int open64(const char *path, int flags, ...) { MODE return do_open(AT_FDCWD, path, flags, mode); }
int openat(int dir, const char *path, int flags, ...) { MODE return do_open(dir, path, flags, mode); }
int openat64(int dir, const char *path, int flags, ...) { MODE return do_open(dir, path, flags, mode); }
/* what a build with _FORTIFY_SOURCE (the package) calls */
int __open_2(const char *path, int flags) { return do_open(AT_FDCWD, path, flags, 0); }
int __open64_2(const char *path, int flags) { return do_open(AT_FDCWD, path, flags, 0); }
int __openat_2(int dir, const char *path, int flags) { return do_open(dir, path, flags, 0); }
int __openat64_2(int dir, const char *path, int flags) { return do_open(dir, path, flags, 0); }
