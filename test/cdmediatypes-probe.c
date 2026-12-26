/* The media types of a CD drive (patches/sg/3749): IOCTL_STORAGE_GET_MEDIA_TYPES and IOCTL_DISK_GET_MEDIA_TYPES
 * give the geometry of the medium in the drive, IOCTL_STORAGE_GET_MEDIA_TYPES_EX lists that medium; an empty
 * drive has none. Argument: "disc" or "empty", what the drive has in it. */
#include <windows.h>
#include <winioctl.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

int main(int argc, char **argv)
{
    BOOL disc = argc > 1 && !strcmp(argv[1], "disc"), ok;
    DISK_GEOMETRY geometry;
    char buffer[1024];
    GET_MEDIA_TYPES *types = (GET_MEDIA_TYPES *)buffer;
    DWORD size;
    HANDLE drive = CreateFileA("\\\\.\\D:", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);

    check(drive != INVALID_HANDLE_VALUE, "the CD drive opens");

    memset(&geometry, 0xcc, sizeof(geometry));
    size = 0;
    ok = DeviceIoControl(drive, IOCTL_STORAGE_GET_MEDIA_TYPES, NULL, 0, &geometry, sizeof(geometry), &size, NULL);
    printf("storage: %d error %lu size %lu\n", ok, ok ? 0 : GetLastError(), size);
    if (disc)
    {
        check(ok && size == sizeof(geometry), "IOCTL_STORAGE_GET_MEDIA_TYPES gives one geometry");
        check(ok && geometry.MediaType == RemovableMedia && geometry.BytesPerSector == 2048 &&
              geometry.Cylinders.QuadPart == 1000 * 75 / (64 * 32), "... the disc's: 2048-byte sectors, its length");
        memset(&geometry, 0xcc, sizeof(geometry));
        ok = DeviceIoControl(drive, IOCTL_DISK_GET_MEDIA_TYPES, NULL, 0, &geometry, sizeof(geometry), &size, NULL);
        check(ok && size == sizeof(geometry) && geometry.BytesPerSector == 2048, "IOCTL_DISK_GET_MEDIA_TYPES gives the same");
    }
    else check(!ok, "IOCTL_STORAGE_GET_MEDIA_TYPES fails on an empty drive");

    memset(buffer, 0xcc, sizeof(buffer));
    ok = DeviceIoControl(drive, IOCTL_STORAGE_GET_MEDIA_TYPES_EX, NULL, 0, buffer, sizeof(buffer), &size, NULL);
    printf("ex: %d error %lu type %#lx count %lu\n", ok, ok ? 0 : GetLastError(), types->DeviceType, types->MediaInfoCount);
    check(ok && types->DeviceType == FILE_DEVICE_CD_ROM, "IOCTL_STORAGE_GET_MEDIA_TYPES_EX: a CD-ROM drive");
    if (disc)
    {
        check(ok && types->MediaInfoCount == 1, "... with one medium");
        check(ok && types->MediaInfo[0].DeviceSpecific.RemovableDiskInfo.MediaType == CD_ROM &&
              types->MediaInfo[0].DeviceSpecific.RemovableDiskInfo.BytesPerSector == 2048 &&
              types->MediaInfo[0].DeviceSpecific.RemovableDiskInfo.MediaCharacteristics ==
              (MEDIA_READ_ONLY | MEDIA_CURRENTLY_MOUNTED), "... a CD, read-only, mounted");
    }
    else check(ok && types->MediaInfoCount == 0, "... with no medium");
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
