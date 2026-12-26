/* A CD drive for test/cdmediatypes-gate.sh on a machine without one: the ioctls Wine's CD driver sends to the
 * file $SG_FAKE_CD are answered here -- one data track of 1000 seconds -- or, while $SG_FAKE_CD.empty exists,
 * as an empty drive does (ENOMEDIUM). Built as an LD_PRELOAD library. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <linux/cdrom.h>
#include <scsi/sg.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int ioctl(int fd, unsigned long request, ...)
{
    static int (*real)(int, unsigned long, ...);
    const char *cd = getenv("SG_FAKE_CD");
    char link[64], path[PATH_MAX], empty[PATH_MAX];
    va_list args;
    ssize_t len;
    void *arg;

    va_start(args, request);
    arg = va_arg(args, void *);
    va_end(args);
    if (!real) real = dlsym(RTLD_NEXT, "ioctl");
    if (cd && ((request >> 8) == 0x53 || request == SG_IO))
    {
        snprintf(link, sizeof(link), "/proc/self/fd/%d", fd);
        if ((len = readlink(link, path, sizeof(path) - 1)) > 0 && (path[len] = 0, !strcmp(path, cd)))
        {
            snprintf(empty, sizeof(empty), "%s.empty", cd);
            if (request == SG_IO)
            {
                struct sg_io_hdr *cmd = arg;
                memset(cmd->dxferp, 0, cmd->dxfer_len);
                cmd->status = 0;
                return 0;
            }
            if (!access(empty, F_OK)) { errno = ENOMEDIUM; return -1; }
            if (request == CDROMREADTOCHDR)
            {
                struct cdrom_tochdr *hdr = arg;
                hdr->cdth_trk0 = hdr->cdth_trk1 = 1;
                return 0;
            }
            if (request == CDROMREADTOCENTRY)
            {
                struct cdrom_tocentry *entry = arg;
                int second = entry->cdte_track == CDROM_LEADOUT ? 1002 : 2;
                entry->cdte_adr = 1;
                entry->cdte_ctrl = CDROM_DATA_TRACK;
                entry->cdte_addr.msf.minute = second / 60;
                entry->cdte_addr.msf.second = second % 60;
                entry->cdte_addr.msf.frame = 0;
                return 0;
            }
            if (request == CDROM_DRIVE_STATUS) return CDS_DISC_OK;
            if (request == CDROM_DISC_STATUS) return CDS_DATA_1;
            return 0;
        }
    }
    return real(fd, request, arg);
}
