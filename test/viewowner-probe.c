/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Prints the Linux owner and group Windows programs are told (FileStatLxInformation). */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>

typedef struct {
    LARGE_INTEGER FileId, CreationTime, LastAccessTime, LastWriteTime, ChangeTime, AllocationSize, EndOfFile;
    ULONG FileAttributes, ReparseTag, NumberOfLinks;
    ACCESS_MASK EffectiveAccess;
    ULONG LxFlags, LxUid, LxGid, LxMode, LxDeviceIdMajor, LxDeviceIdMinor;
} STAT_LX;

int main(int argc, char **argv)
{
    int i;
    for (i = 1; i < argc; i++) {
        HANDLE h = CreateFileA(argv[i], FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                               OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
        IO_STATUS_BLOCK io;
        STAT_LX info;
        NTSTATUS st;
        if (h == INVALID_HANDLE_VALUE) { printf("%s: open failed %lu\n", argv[i], GetLastError()); continue; }
        st = NtQueryInformationFile(h, &io, &info, sizeof(info), 70 /* FileStatLxInformation */);
        if (st) printf("%s: status %08lx\n", argv[i], (unsigned long)st);
        else printf("%lu:%lu\n", info.LxUid, info.LxGid);
        CloseHandle(h);
    }
    return 0;
}
