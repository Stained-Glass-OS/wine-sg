/* cddrive-probe.c LETTER [eject|load|dismount]: what a program reaches of a CD drive, for test/cddrive-gate.sh */
#include <windows.h>
#include <winioctl.h>
#include <ntddcdrm.h>
#include <ntddscsi.h>
#include <stdio.h>
#include <string.h>

static void result(const char *key, BOOL ok)
{
    DWORD error = GetLastError();
    if (ok) printf("%s=ok\n", key);
    else printf("%s=error %lu\n", key, error);
}

static HANDLE cd_open(const char *path, DWORD access, DWORD flags)
{
    return CreateFileA(path, access, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, flags, NULL);
}

static void try_open(const char *key, const char *path, DWORD access)
{
    HANDLE h = cd_open(path, access, 0);
    result(key, h != INVALID_HANDLE_VALUE);
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
}

int main(int argc, char **argv)
{
    static BYTE buffer[65536];
    char path[] = "\\\\.\\X:", root[] = "X:\\", volume[128] = "", device[128] = "";
    const char *what = argc > 2 ? argv[2] : "";
    STORAGE_DEVICE_NUMBER number;
    struct { SCSI_PASS_THROUGH spt; BYTE sense[32]; BYTE data[2048]; } scsi = { { 0 } };
    PREVENT_MEDIA_REMOVAL prevent = { FALSE };
    LARGE_INTEGER pos;
    OVERLAPPED ov = { 0 };
    CDROM_TOC toc;
    DWORD n = 0, i, sum;
    HANDLE h, rw, dup;
    BOOL ok;

    path[4] = root[0] = argv[1][0];
    printf("type=%u\n", GetDriveTypeA(root));
    try_open("open", path, GENERIC_READ);
    try_open("open_rw", path, GENERIC_READ | GENERIC_WRITE);
    try_open("open_query", path, 0);
    /* its device's own name: \Device\CdRomN */
    if (QueryDosDeviceA(path + 4, device, sizeof(device)) && !strncmp(device, "\\Device\\", 8))
    {
        printf("device=%s\n", device);
        memcpy(device + 4, "\\\\.\\", 4);
        try_open("open_device", device + 4, GENERIC_READ);
    }
    if (GetVolumeNameForVolumeMountPointA(root, volume, sizeof(volume)) && volume[0])
    {
        volume[strlen(volume) - 1] = 0;
        try_open("open_volume", volume, GENERIC_READ);
    }
    if ((h = cd_open(path, GENERIC_READ, 0)) == INVALID_HANDLE_VALUE) return 1;

    if (!strcmp(what, "eject") || !strcmp(what, "load") || !strcmp(what, "dismount"))
    {
        result("lock", DeviceIoControl(h, FSCTL_LOCK_VOLUME, NULL, 0, NULL, 0, &n, NULL));
        result("dismount", DeviceIoControl(h, FSCTL_DISMOUNT_VOLUME, NULL, 0, NULL, 0, &n, NULL));
        if (!strcmp(what, "dismount")) return 0;
        result("removal", DeviceIoControl(h, IOCTL_STORAGE_MEDIA_REMOVAL, &prevent, sizeof(prevent), NULL, 0, &n, NULL));
        result(what, DeviceIoControl(h, what[0] == 'e' ? IOCTL_STORAGE_EJECT_MEDIA : IOCTL_STORAGE_LOAD_MEDIA,
                                     NULL, 0, NULL, 0, &n, NULL));
        return 0;
    }

    result("verify", DeviceIoControl(h, IOCTL_STORAGE_CHECK_VERIFY, NULL, 0, NULL, 0, &n, NULL));
    ok = DeviceIoControl(h, IOCTL_STORAGE_GET_DEVICE_NUMBER, NULL, 0, &number, sizeof(number), &n, NULL);
    result("number", ok);
    if (ok) printf("device_type=%lu\n", number.DeviceType);

    pos.QuadPart = 16 * 2048;  /* the volume descriptor */
    SetFilePointerEx(h, pos, NULL, FILE_BEGIN);
    ok = ReadFile(h, buffer, 2048, &n, NULL);
    result("read", ok && n == 2048);
    if (ok) printf("magic=%.5s label=%.8s\n", buffer + 1, buffer + 40);
    /* the whole disc in order, from the start */
    pos.QuadPart = 0;
    SetFilePointerEx(h, pos, NULL, FILE_BEGIN);
    for (sum = 0, pos.QuadPart = 0; ReadFile(h, buffer, sizeof(buffer), &n, NULL) && n; pos.QuadPart += n)
        for (i = 0; i < n; i++) sum = ((sum << 5) | (sum >> 27)) + buffer[i];
    printf("disc=%lld sum=%08lx\n", (long long)pos.QuadPart, sum);

    ok = DeviceIoControl(h, IOCTL_CDROM_READ_TOC, NULL, 0, &toc, sizeof(toc), &n, NULL);
    result("toc", ok);
    if (ok) printf("tracks=%u-%u data=%d\n", toc.FirstTrack, toc.LastTrack, !!(toc.TrackData[0].Control & 4));

    /* IOCTL_SCSI_PASS_THROUGH is defined for a handle with read and write access */
    if ((rw = cd_open(path, GENERIC_READ | GENERIC_WRITE, 0)) == INVALID_HANDLE_VALUE) return 1;
    result("inquiry_readonly", DeviceIoControl(h, IOCTL_SCSI_PASS_THROUGH, &scsi, sizeof(scsi), &scsi, sizeof(scsi), &n, NULL));
    memset(&scsi, 0, sizeof(scsi));  /* INQUIRY */
    scsi.spt.Length = sizeof(scsi.spt);
    scsi.spt.CdbLength = 6;
    scsi.spt.SenseInfoLength = sizeof(scsi.sense);
    scsi.spt.DataIn = SCSI_IOCTL_DATA_IN;
    scsi.spt.DataTransferLength = 36;
    scsi.spt.TimeOutValue = 10;
    scsi.spt.SenseInfoOffset = (BYTE *)scsi.sense - (BYTE *)&scsi;
    scsi.spt.DataBufferOffset = scsi.data - (BYTE *)&scsi;
    scsi.spt.Cdb[0] = 0x12;
    scsi.spt.Cdb[4] = 36;
    ok = DeviceIoControl(rw, IOCTL_SCSI_PASS_THROUGH, &scsi, sizeof(scsi), &scsi, sizeof(scsi), &n, NULL);
    result("inquiry", ok);
    if (ok) printf("vendor=%.8s peripheral=%u\n", scsi.data + 8, scsi.data[0] & 31);
    /* a command Linux lets only a privileged process send (WRITE BUFFER: new firmware), to no buffer */
    memset(&scsi, 0, sizeof(scsi));
    scsi.spt.Length = sizeof(scsi.spt);
    scsi.spt.CdbLength = 10;
    scsi.spt.SenseInfoLength = sizeof(scsi.sense);
    scsi.spt.DataIn = SCSI_IOCTL_DATA_OUT;
    scsi.spt.TimeOutValue = 10;
    scsi.spt.SenseInfoOffset = (BYTE *)scsi.sense - (BYTE *)&scsi;
    scsi.spt.DataBufferOffset = scsi.data - (BYTE *)&scsi;
    scsi.spt.Cdb[0] = 0x3b;
    ok = DeviceIoControl(rw, IOCTL_SCSI_PASS_THROUGH, &scsi, sizeof(scsi), &scsi, sizeof(scsi), &n, NULL);
    result("privileged", ok);
    CloseHandle(rw);

    if (DuplicateHandle(GetCurrentProcess(), h, GetCurrentProcess(), &dup, 0, FALSE, DUPLICATE_SAME_ACCESS))
    {
        CloseHandle(h);
        pos.QuadPart = 16 * 2048;
        SetFilePointerEx(dup, pos, NULL, FILE_BEGIN);
        result("read_duplicate", ReadFile(dup, buffer, 2048, &n, NULL) && n == 2048 && !memcmp(buffer + 1, "CD001", 5));
        CloseHandle(dup);
    }
    if ((h = cd_open(path, GENERIC_READ, FILE_FLAG_OVERLAPPED)) != INVALID_HANDLE_VALUE)
    {
        ov.hEvent = CreateEventA(NULL, TRUE, FALSE, NULL);
        ov.Offset = 16 * 2048;
        memset(buffer, 0, 2048);
        ok = ReadFile(h, buffer, 2048, NULL, &ov) || GetLastError() == ERROR_IO_PENDING;
        if (ok) ok = GetOverlappedResult(h, &ov, &n, TRUE);
        result("read_overlapped", ok && n == 2048 && !memcmp(buffer + 1, "CD001", 5));
        CloseHandle(h);
    }
    return 0;
}
