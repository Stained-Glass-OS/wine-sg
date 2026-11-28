/* intllive-probe: the user's formats as a running program sees them, before and
 * after Control Panel\International changes under it (test/intllive-gate.sh,
 * patch 8500).
 *
 *   intllive-probe READY_FILE      prints "BEFORE <short date> <short time> <date>",
 *                                  creates READY_FILE, then for up to 15 s looks
 *                                  again every 100 ms and prints
 *                                  "AFTER <short date> <short time> <date> <ms>"
 *                                  once the short date has changed (or
 *                                  "UNCHANGED" when it never does)
 */
#include <windows.h>
#include <stdio.h>

static void now(WCHAR *sdate, WCHAR *stime, WCHAR *date)
{
    SYSTEMTIME st = { 2026, 9, 5, 25, 14, 5, 0, 0 };
    GetLocaleInfoW(LOCALE_USER_DEFAULT, LOCALE_SSHORTDATE, sdate, 80);
    GetLocaleInfoW(LOCALE_USER_DEFAULT, LOCALE_SSHORTTIME, stime, 80);
    GetDateFormatW(LOCALE_USER_DEFAULT, DATE_SHORTDATE, &st, NULL, date, 80);
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR sd[80], st[80], d[80], sd2[80], st2[80], d2[80];
    DWORD start;
    HANDLE f;
    int i;

    if (argc < 2) return 2;
    now(sd, st, d);
    wprintf(L"BEFORE %ls %ls %ls\n", sd, st, d);
    fflush(stdout);
    f = CreateFileW(argv[1], GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
    start = GetTickCount();
    for (i = 0; i < 150; i++)
    {
        Sleep(100);
        now(sd2, st2, d2);
        if (wcscmp(sd2, sd))
        {
            wprintf(L"AFTER %ls %ls %ls %lu\n", sd2, st2, d2, GetTickCount() - start);
            return 0;
        }
    }
    wprintf(L"UNCHANGED %ls %ls %ls\n", sd2, st2, d2);
    return 1;
}
