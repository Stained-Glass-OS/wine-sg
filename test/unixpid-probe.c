/* unixpid-probe: for unixpid-gate.sh (wine-sg 8882, GitHub #42). Starts a
 * child (itself, "child", which waits), then asks NtQueryInformationProcess
 * (ProcessWineUnixPid, 1003) for its own Linux PID and the child's.
 * Prints "SELF <pid>", "CHILD <pid>", "SHORT <status>" (a short buffer),
 * "LIMITED <status>" (a handle without PROCESS_QUERY_INFORMATION).
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>
#include <string.h>

#define ProcessWineUnixPid_ 1003

int main(int argc, char **argv)
{
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    char cmd[MAX_PATH + 16];
    int upid = 0;
    short small = 0;
    NTSTATUS st;
    HANDLE h;

    if (argc > 1 && !strcmp(argv[1], "child")) { Sleep(60000); return 0; }
    GetModuleFileNameA(NULL, cmd, MAX_PATH);
    strcat(cmd, " child");
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) { printf("CREATE %lu\n", GetLastError()); return 1; }
    Sleep(1000);
    st = NtQueryInformationProcess(GetCurrentProcess(), ProcessWineUnixPid_, &upid, sizeof(upid), NULL);
    printf("SELF %d %08lx\n", st ? -1 : upid, (unsigned long)st);
    upid = 0;
    st = NtQueryInformationProcess(pi.hProcess, ProcessWineUnixPid_, &upid, sizeof(upid), NULL);
    printf("CHILD %d %08lx\n", st ? -1 : upid, (unsigned long)st);
    st = NtQueryInformationProcess(pi.hProcess, ProcessWineUnixPid_, &small, sizeof(small), NULL);
    printf("SHORT %08lx\n", (unsigned long)st);
    if ((h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pi.dwProcessId)))
    {
        st = NtQueryInformationProcess(h, ProcessWineUnixPid_, &upid, sizeof(upid), NULL);
        printf("LIMITED %08lx\n", (unsigned long)st);
        CloseHandle(h);
    }
    fflush(stdout);
    Sleep(3000);    /* the gate looks the PIDs up in /proc meanwhile */
    TerminateProcess(pi.hProcess, 0);
    return 0;
}
