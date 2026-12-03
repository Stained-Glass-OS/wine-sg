/* test/hangup-gate.sh (patches/sg/8324; ledger i1417): a process killed from outside ends with a
 * nonzero code; one that exits keeps its own.
 *   hangup-probe.exe watch ARGS...   starts "hangup-probe.exe ARGS...", prints "started", waits, prints
 *                                    "exit: N" (the child's exit code)
 *   hangup-probe.exe sleep N         N threads (and the main one) wait for ever, to be killed: with
 *                                    many threads the server sees their sockets hang up before the
 *                                    process's own pipe (as for the shell's explorer)
 *   hangup-probe.exe exit N          ExitProcess(N)
 *   hangup-probe.exe thread N        a thread that ends itself with N; prints "thread: N" */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

static DWORD WINAPI sleeper(void *arg) { Sleep(INFINITE); return 0; }
static DWORD WINAPI ender(void *arg) { ExitThread((DWORD)(ULONG_PTR)arg); }

int wmain(int argc, WCHAR **argv)
{
    if (argc >= 3 && !wcscmp(argv[1], L"watch"))
    {
        WCHAR cmd[512], self[MAX_PATH];
        STARTUPINFOW si = { sizeof(si) };
        PROCESS_INFORMATION pi;
        DWORD code = 12345;
        int i;

        GetModuleFileNameW(NULL, self, MAX_PATH);
        swprintf(cmd, ARRAYSIZE(cmd), L"\"%ls\"", self);
        for (i = 2; i < argc; i++) { wcscat(cmd, L" "); wcscat(cmd, argv[i]); }
        if (!CreateProcessW(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi))
        {
            printf("start failed %lu\n", GetLastError());
            return 1;
        }
        printf("started\n");
        fflush(stdout);
        if (WaitForSingleObject(pi.hProcess, 60000)) printf("exit: still running\n");
        else
        {
            GetExitCodeProcess(pi.hProcess, &code);
            printf("exit: %lu\n", code);
        }
        fflush(stdout);
        return 0;
    }
    if (argc >= 3 && !wcscmp(argv[1], L"sleep"))
    {
        int i, n = _wtoi(argv[2]);
        for (i = 0; i < n; i++) CloseHandle(CreateThread(NULL, 0, sleeper, NULL, 0, NULL));
        Sleep(INFINITE);
        return 0;
    }
    if (argc >= 3 && !wcscmp(argv[1], L"exit")) ExitProcess(_wtoi(argv[2]));
    if (argc >= 3 && !wcscmp(argv[1], L"thread"))
    {
        HANDLE t = CreateThread(NULL, 0, ender, (void *)(ULONG_PTR)_wtoi(argv[2]), 0, NULL);
        DWORD code = 12345;
        WaitForSingleObject(t, 10000);
        GetExitCodeThread(t, &code);
        printf("thread: %lu\n", code);
        fflush(stdout);
        return 0;
    }
    return 2;
}
