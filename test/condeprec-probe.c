/* Deprecated console APIs fail as on Windows 10 1709+ (patches/sg/8101; test/condeprec-gate.sh):
 * SetConsoleIcon, SetConsoleKeyShortcuts, SetConsoleFont, GetConsoleFontInfo and
 * GetNumberOfConsoleFonts -- the console host answers E_NOTIMPL, the call fails and the last
 * error is LOWORD(E_NOTIMPL). Wine said ERROR_CALL_NOT_IMPLEMENTED for two and counted one font. */
#include <windows.h>
#include <stdio.h>

static int failures;
static void check(int ok, const char *what, DWORD err)
{
    printf("%s  %s (last error %lu)\n", ok ? "PASS" : "FAIL", what, err);
    if (!ok) failures++;
}

int main(void)
{
    HMODULE k32 = GetModuleHandleA("kernel32.dll");
    BOOL (WINAPI *pSetConsoleIcon)(HICON) = (void *)GetProcAddress(k32, "SetConsoleIcon");
    BOOL (WINAPI *pSetConsoleKeyShortcuts)(BOOL, BYTE, void *, DWORD) = (void *)GetProcAddress(k32, "SetConsoleKeyShortcuts");
    BOOL (WINAPI *pSetConsoleFont)(HANDLE, DWORD) = (void *)GetProcAddress(k32, "SetConsoleFont");
    BOOL (WINAPI *pGetConsoleFontInfo)(HANDLE, BOOL, DWORD, CONSOLE_FONT_INFO *) = (void *)GetProcAddress(k32, "GetConsoleFontInfo");
    DWORD (WINAPI *pGetNumberOfConsoleFonts)(void) = (void *)GetProcAddress(k32, "GetNumberOfConsoleFonts");
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    CONSOLE_FONT_INFO cfi[4];
    const DWORD notimpl = LOWORD(E_NOTIMPL);
    DWORD n;
    BOOL ret;

    if (!pSetConsoleIcon || !pSetConsoleKeyShortcuts || !pSetConsoleFont || !pGetConsoleFontInfo || !pGetNumberOfConsoleFonts)
    {
        printf("FAIL  kernel32 exports\nRESULT: FAIL\n");
        return 1;
    }
    SetLastError(0xdeadbeef);
    ret = pSetConsoleIcon(LoadIconA(NULL, (LPCSTR)IDI_APPLICATION));
    check(!ret && GetLastError() == notimpl, "SetConsoleIcon fails with LOWORD(E_NOTIMPL)", GetLastError());
    SetLastError(0xdeadbeef);
    ret = pSetConsoleKeyShortcuts(TRUE, 0, NULL, 0);
    check(!ret && GetLastError() == notimpl, "SetConsoleKeyShortcuts fails with LOWORD(E_NOTIMPL)", GetLastError());
    SetLastError(0xdeadbeef);
    ret = pSetConsoleFont(out, 0);
    check(!ret && GetLastError() == notimpl, "SetConsoleFont fails with LOWORD(E_NOTIMPL)", GetLastError());
    SetLastError(0xdeadbeef);
    ret = pGetConsoleFontInfo(out, FALSE, 4, cfi);
    check(!ret && GetLastError() == notimpl, "GetConsoleFontInfo fails with LOWORD(E_NOTIMPL)", GetLastError());
    SetLastError(0xdeadbeef);
    n = pGetNumberOfConsoleFonts();
    check(n == 0 && GetLastError() == notimpl, "GetNumberOfConsoleFonts counts no fonts, LOWORD(E_NOTIMPL)", GetLastError());
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
