/* msienum-probe: MsiEnumComponentsW over many components (8388), for
 * test/msienum-gate.sh. Each index was found by walking every key before it,
 * so enumerating them all took quadratic time (Bulk Crap Uninstaller spent
 * hours on a machine with 13,600 components); and each user's components
 * after the first user's were counted from where the previous user's ended,
 * so some were never listed. Writes N machine components and 3 for each of
 * two users, then enumerates them all and times it. Prints name=value lines.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <msi.h>
#include <stdio.h>
#include <stdlib.h>

#define BASE "Software\\Microsoft\\Windows\\CurrentVersion\\Installer\\UserData\\"

static void make(const char *user, int n, int tag)
{
    char path[512];
    HKEY key;
    int i;
    for (i = 0; i < n; i++)
    {
        /* a squashed GUID: 32 hex digits */
        snprintf(path, sizeof(path), BASE "%s\\Components\\%08X%08X0000000000000000", user, tag, i);
        if (!RegCreateKeyExA(HKEY_LOCAL_MACHINE, path, 0, NULL, 0, KEY_ALL_ACCESS | KEY_WOW64_64KEY, NULL, &key, NULL))
            RegCloseKey(key);
    }
}

int main(int argc, char **argv)
{
    int n = argc > 1 ? atoi(argv[1]) : 3000, count = 0, mine = 0, users = 0;
    WCHAR guid[39];
    DWORD start, ms;
    UINT r;

    make("S-1-5-18", n, 0x11111111);
    make("S-1-5-21-1-2-3-1001", 3, 0x22222222);
    make("S-1-5-21-1-2-3-1002", 3, 0x33333333);
    start = GetTickCount();
    while (!(r = MsiEnumComponentsW(count, guid)))
    {
        count++;
        if (!wcsncmp(guid + 1, L"11111111", 8) || !wcsncmp(guid + 1, L"22222222", 8) || !wcsncmp(guid + 1, L"33333333", 8))
        {
            mine++;
            if (wcsncmp(guid + 1, L"11111111", 8)) users++;
        }
        if (count > n + 10000) break;
    }
    ms = GetTickCount() - start;
    printf("end=%d (%u)\n", r == ERROR_NO_MORE_ITEMS, r);
    printf("all_listed=%d (%d of %d)\n", mine == n + 6, mine, n + 6);
    printf("users_listed=%d (%d of 6)\n", users == 6, users);
    printf("fast=%d (%lu ms for %d)\n", ms < 10000, ms, count);
    printf("done=1\n");
    return 0;
}
