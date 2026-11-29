/* elevdenied gate probe (wine-sg 8152): an elevated program the broker could not read.
 *   elevdenied-probe.exe runas WORD   ShellExecuteEx "runas" this program with WORD as its
 *                                     argument (the stand-in sg-elevate acts on it), without
 *                                     error UI; prints "RUNAS ok CODE" or "RUNAS failed ERROR"
 *   elevdenied-probe.exe exit         (the elevated side) end with 7 */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    WCHAR self[MAX_PATH], params[64];
    SHELLEXECUTEINFOW sei = { sizeof(sei) };
    DWORD code = 0xdeadbeef;

    if (argc > 1 && !strcmp(argv[1], "exit")) return 7;
    if (argc < 3 || strcmp(argv[1], "runas")) return 2;
    GetModuleFileNameW(NULL, self, MAX_PATH);
    MultiByteToWideChar(CP_ACP, 0, argv[2], -1, params, ARRAYSIZE(params));
    sei.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_FLAG_NO_UI;
    sei.lpVerb = L"runas";
    sei.lpFile = self;
    sei.lpParameters = params;
    sei.nShow = SW_SHOWNORMAL;
    SetLastError(0xdeadbeef);
    if (!ShellExecuteExW(&sei)) { printf("RUNAS failed %lu inst %Iu\n", GetLastError(), (ULONG_PTR)sei.hInstApp); return 1; }
    if (sei.hProcess) { WaitForSingleObject(sei.hProcess, 60000); GetExitCodeProcess(sei.hProcess, &code); }
    printf("RUNAS ok %lu\n", code);
    return 0;
}
