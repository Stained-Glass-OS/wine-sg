/* envstrings-probe: SetEnvironmentStringsW with cmd.exe's own block, and
 * cmd.exe's endlocal through it (8381, 8382), for test/envstrings-gate.sh.
 *
 *  - a block holding a drive's directory ("=C:=C:\windows", as cmd.exe
 *    keeps them) is taken whole, and the "=C:" variable reads back; a name
 *    that is only "=" is still refused (ERROR_INVALID_PARAMETER);
 *  - cmd.exe imports SetEnvironmentStringsW: Clink (which Tabby starts in
 *    its cmd tabs) hooks it in cmd's import table, and without it printed
 *    "Unable to inject Clink";
 *  - DIR\envstrings.cmd (written by the gate) runs: setlocal, set, cd,
 *    endlocal -- the variable is gone and the directory is back.
 *
 * Prints name=value lines.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int imports(const char *path, const char *name)
{
    HMODULE m = LoadLibraryExA(path, NULL, DONT_RESOLVE_DLL_REFERENCES);
    IMAGE_NT_HEADERS *nt;
    IMAGE_IMPORT_DESCRIPTOR *d;
    DWORD rva;
    BYTE *base = (BYTE *)((ULONG_PTR)m & ~(ULONG_PTR)3);

    if (!m) return -1;
    nt = (IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    rva = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!rva) return 0;
    for (d = (IMAGE_IMPORT_DESCRIPTOR *)(base + rva); d->Name; d++)
    {
        IMAGE_THUNK_DATA *t = (IMAGE_THUNK_DATA *)(base + (d->OriginalFirstThunk ? d->OriginalFirstThunk : d->FirstThunk));
        for (; t->u1.AddressOfData; t++)
        {
            if (IMAGE_SNAP_BY_ORDINAL(t->u1.Ordinal)) continue;
            if (!strcmp((char *)((IMAGE_IMPORT_BY_NAME *)(base + t->u1.AddressOfData))->Name, name)) return 1;
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    static WCHAR block[] = L"=C:=C:\\windows\0SGPROBE=one\0PATH=C:\\windows\\system32\0\0";
    static WCHAR bad[] = L"=\0\0";
    WCHAR *old = GetEnvironmentStringsW(), value[MAX_PATH];
    char sys[MAX_PATH];
    BOOL ok;
    int r;

    ok = SetEnvironmentStringsW(block);
    printf("drive_block=%d (%lu)\n", ok, ok ? 0 : GetLastError());
    value[0] = 0;
    GetEnvironmentVariableW(L"=C:", value, MAX_PATH);
    printf("drive_var=%d\n", !wcscmp(value, L"C:\\windows"));
    value[0] = 0;
    GetEnvironmentVariableW(L"SGPROBE", value, MAX_PATH);
    printf("plain_var=%d\n", !wcscmp(value, L"one"));
    SetLastError(0xdeadbeef);
    ok = SetEnvironmentStringsW(bad);
    printf("empty_name_refused=%d\n", !ok && GetLastError() == ERROR_INVALID_PARAMETER);
    ok = SetEnvironmentStringsW(old);
    printf("restored=%d\n", ok);
    FreeEnvironmentStringsW(old);

    GetSystemDirectoryA(sys, MAX_PATH);
    strcat(sys, "\\cmd.exe");
    r = imports(sys, "SetEnvironmentStringsW");
    printf("cmd_imports=%d\n", r == 1);

    if (argc > 1)
    {
        char cmd[MAX_PATH * 2];
        snprintf(cmd, sizeof(cmd), "cmd.exe /c \"%s\\envstrings.cmd\"", argv[1]);
        fflush(stdout);
        system(cmd);
    }
    printf("done=1\n");
    return 0;
}
