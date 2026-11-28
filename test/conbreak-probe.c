/* Ctrl+Break reaches a console program's control handlers (patches/sg/8105; test/conbreak-gate.sh).
 * Wine sent Ctrl+Break as SIGQUIT, which ends the thread it reaches: the program died without its
 * handler being asked (exit code 0). Now, as on Windows: a handler gets CTRL_BREAK_EVENT and the
 * program goes on when it says TRUE; with no handler the default one ends the program with
 * STATUS_CONTROL_C_EXIT. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
    fflush(stdout);
}

static volatile LONG got = -1;
static BOOL WINAPI child_handler(DWORD type)
{
    InterlockedExchange(&got, type);
    return TRUE;
}

static BOOL WINAPI parent_handler(DWORD type)
{
    return TRUE;
}

static BOOL start(const char *arg, PROCESS_INFORMATION *pi)
{
    char self[MAX_PATH], cmd[MAX_PATH + 32];
    STARTUPINFOA si = { sizeof(si) };
    GetModuleFileNameA(NULL, self, sizeof(self));
    snprintf(cmd, sizeof(cmd), "\"%s\" %s", self, arg);
    return CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, pi);
}

int main(int argc, char **argv)
{
    PROCESS_INFORMATION pi;
    DWORD code;
    int i;

    if (argc > 1 && !strcmp(argv[1], "handler"))
    {
        SetConsoleCtrlHandler(child_handler, TRUE);
        for (i = 0; i < 100 && got == -1; i++) Sleep(100);
        if (got == -1) return 2;          /* no event came */
        Sleep(500);                       /* still alive after saying TRUE */
        return 100 + got;                 /* 101: CTRL_BREAK_EVENT */
    }
    if (argc > 1 && !strcmp(argv[1], "plain")) { Sleep(10000); return 3; }

    FreeConsole();
    check(AllocConsole(), "a console of the probe's own (AllocConsole)");
    SetConsoleCtrlHandler(parent_handler, TRUE);

    if (!start("handler", &pi)) { check(0, "start the child"); goto done; }
    Sleep(1500);
    check(GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, 0), "Ctrl+Break sent");
    WaitForSingleObject(pi.hProcess, 15000);
    GetExitCodeProcess(pi.hProcess, &code);
    printf("child with a handler exited %#lx\n", code);
    check(code == 101, "a handler gets CTRL_BREAK_EVENT and the program goes on");
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);

    if (!start("plain", &pi)) { check(0, "start the plain child"); goto done; }
    Sleep(1500);
    GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, 0);
    if (WaitForSingleObject(pi.hProcess, 8000)) TerminateProcess(pi.hProcess, 9);
    GetExitCodeProcess(pi.hProcess, &code);
    printf("child without a handler exited %#lx\n", code);
    check(code == STATUS_CONTROL_C_EXIT, "with no handler the program ends with STATUS_CONTROL_C_EXIT");
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
done:
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures;
}
