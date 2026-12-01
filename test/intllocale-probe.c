/* intllocale-probe: the user's locale as a running program sees it, before and
 * after Settings > Region chooses another regional format under it
 * (test/intllocale-gate.sh, patch 8655).
 *
 *   intllocale-probe READY_FILE    prints "BEFORE <locale name> <September's name>",
 *                                  creates READY_FILE, then for up to 15 s looks
 *                                  again every 100 ms and prints "AFTER <name>
 *                                  <month> <lcid>" once the locale name changed
 *                                  (or "UNCHANGED")
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <windows.h>
#include <stdio.h>

static void now(WCHAR *name, WCHAR *month)
{
    SYSTEMTIME st = { 2026, 9, 5, 25, 14, 5, 0, 0 };
    GetUserDefaultLocaleName(name, LOCALE_NAME_MAX_LENGTH);
    GetDateFormatW(LOCALE_USER_DEFAULT, 0, &st, L"MMMM", month, 80);
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR n[LOCALE_NAME_MAX_LENGTH], m[80], n2[LOCALE_NAME_MAX_LENGTH], m2[80];
    HANDLE f;
    int i;

    if (argc < 2) return 2;
    now(n, m);
    wprintf(L"BEFORE %ls %ls\n", n, m);
    fflush(stdout);
    f = CreateFileW(argv[1], GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
    for (i = 0; i < 150; i++)
    {
        Sleep(100);
        now(n2, m2);
        if (wcscmp(n2, n))
        {
            wprintf(L"AFTER %ls %ls %04lx\n", n2, m2, GetUserDefaultLCID());
            return 0;
        }
    }
    wprintf(L"UNCHANGED %ls %ls\n", n2, m2);
    return 1;
}
