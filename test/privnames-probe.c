/* privnames-probe: LookupPrivilegeValue / LookupPrivilegeName for the privileges Windows numbers
 * 31-36 (patches/sg/8160). One line per check: "<name> <ok> <value or error>". */
#include <windows.h>
#include <stdio.h>

static const WCHAR *names[] = {
    L"SeTrustedCredManAccessPrivilege", L"SeRelabelPrivilege", L"SeIncreaseWorkingSetPrivilege",
    L"SeTimeZonePrivilege", L"SeCreateSymbolicLinkPrivilege", L"SeDelegateSessionUserImpersonatePrivilege",
};

int main(void)
{
    LUID luid;
    WCHAR name[128], display[256];
    char nameA[128];
    DWORD n, lang, i;
    BOOL ok;

    for (i = 0; i < ARRAYSIZE(names); i++)
    {
        SetLastError(0xdeadbeef);
        ok = LookupPrivilegeValueW(NULL, names[i], &luid);
        printf("value-%lu %d %lu\n", i + 31, ok, ok ? luid.LowPart + (luid.HighPart ? 1000000 : 0) : GetLastError());
    }
    for (i = 31; i <= 37; i++)
    {
        luid.LowPart = i; luid.HighPart = 0; n = ARRAYSIZE(name);
        SetLastError(0xdeadbeef);
        ok = LookupPrivilegeNameW(NULL, &luid, name, &n);
        if (ok) printf("name-%lu 1 %ls %lu\n", i, name, n);
        else printf("name-%lu 0 %lu\n", i, GetLastError());
    }
    /* the A forms, case-insensitive as Windows */
    ok = LookupPrivilegeValueA(NULL, "setimezoneprivilege", &luid);
    printf("value-a %d %lu\n", ok, ok ? luid.LowPart : GetLastError());
    luid.LowPart = 35; luid.HighPart = 0; n = sizeof(nameA);
    ok = LookupPrivilegeNameA(NULL, &luid, nameA, &n);
    printf("name-a %d %s\n", ok, ok ? nameA : "-");
    /* a short buffer: the size needed */
    luid.LowPart = 36; n = 4;
    ok = LookupPrivilegeNameW(NULL, &luid, name, &n);
    printf("name-short %d %lu %lu\n", ok, GetLastError(), n);
    n = ARRAYSIZE(display);
    ok = LookupPrivilegeDisplayNameW(NULL, L"SeTimeZonePrivilege", display, &n, &lang);
    printf("display %d %ls\n", ok, ok ? display : L"-");
    /* the old range still answers */
    ok = LookupPrivilegeValueW(NULL, L"SeCreateGlobalPrivilege", &luid);
    printf("value-30 %d %lu\n", ok, luid.LowPart);
    return 0;
}
