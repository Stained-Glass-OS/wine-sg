/* The desktop's shell is in no program's job (patches/sg/8100; test/shelljob-gate.sh).
 *
 * Godot's *_console.exe wrapper puts the game in a kill-on-close job with a completion port
 * and waits for JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO. When the game was the first program to
 * want the desktop window, Wine started the desktop's explorer.exe from inside the game --
 * and so inside the game's job: the job never emptied, the wrapper waited for ever, and
 * closing the job would have killed the desktop. On Windows win32k makes desktops and the
 * shell runs outside every program's job.
 *
 * parent: job (kill on close + completion port), starts "child" suspended, assigns, resumes.
 * child:  creates a window (the desktop's shell starts now), starts a window-owning "holder"
 *         outside the job (breakaway: it keeps the desktop, and so its shell, alive), checks that
 *         it and a process it starts are in a job and explorer.exe is in none; exits.
 * parent: ACTIVE_PROCESS_ZERO must come; explorer.exe is not in the job and outlives the
 *         job's close. Prints PASS/FAIL lines and RESULT. */
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
    fflush(stdout);
}

static DWORD find_explorer(void)
{
    PROCESSENTRY32W pe = { sizeof(pe) };
    DWORD pid = 0;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    if (Process32FirstW(snap, &pe))
        do if (!lstrcmpiW(pe.szExeFile, L"explorer.exe")) { pid = pe.th32ProcessID; break; }
        while (Process32NextW(snap, &pe));
    CloseHandle(snap);
    return pid;
}

static BOOL start_self(const char *arg, DWORD flags, PROCESS_INFORMATION *pi)
{
    char self[MAX_PATH], cmd[MAX_PATH + 32];
    STARTUPINFOA si = { sizeof(si) };
    GetModuleFileNameA(NULL, self, sizeof(self));
    snprintf(cmd, sizeof(cmd), "\"%s\" %s", self, arg);
    return CreateProcessA(NULL, cmd, NULL, NULL, FALSE, flags, NULL, NULL, &si, pi);
}

/* outside the job (breakaway): keeps the desktop in use while the parent looks at the shell */
static int holder(void)
{
    typedef HWND (WINAPI *create_t)(DWORD, LPCSTR, LPCSTR, DWORD, int, int, int, int, HWND, HMENU, HINSTANCE, LPVOID);
    create_t create = (create_t)GetProcAddress(LoadLibraryA("user32.dll"), "CreateWindowExA");
    create(0, "STATIC", "holder", WS_OVERLAPPEDWINDOW, 0, 0, 100, 100, NULL, NULL, NULL, NULL);
    Sleep(12000);
    return 0;
}

static int child(void)
{
    typedef HWND (WINAPI *create_t)(DWORD, LPCSTR, LPCSTR, DWORD, int, int, int, int, HWND, HMENU, HINSTANCE, LPVOID);
    HMODULE user32 = LoadLibraryA("user32.dll");
    create_t create = (create_t)GetProcAddress(user32, "CreateWindowExA");
    PROCESS_INFORMATION pi = {0}, hold;
    DWORD explorer;
    HANDLE eh;
    BOOL in_job = FALSE, explorer_in = FALSE, self_in = FALSE;
    HWND hwnd = create(0, "STATIC", "shelljob", WS_OVERLAPPEDWINDOW, 0, 0, 100, 100, NULL, NULL, NULL, NULL);

    printf("child: window %p\n", hwnd);
    explorer = find_explorer();
    check(explorer != 0, "child: the desktop's explorer.exe runs after the first window");
    if (start_self("holder", CREATE_BREAKAWAY_FROM_JOB, &hold))
    {
        CloseHandle(hold.hProcess);
        CloseHandle(hold.hThread);
    }
    else check(0, "child: CreateProcess holder (breakaway)");
    if (start_self("grandchild", 0, &pi))
    {
        IsProcessInJob(pi.hProcess, NULL, &in_job);
        check(in_job, "child: a process the program starts is still in its job");
    }
    else check(0, "child: CreateProcess grandchild");
    IsProcessInJob(GetCurrentProcess(), NULL, &self_in);
    check(self_in, "child: the program is in its job");
    if (explorer && (eh = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, explorer)))
    {
        explorer_in = TRUE;
        check(IsProcessInJob(eh, NULL, &explorer_in) && !explorer_in,
              "child: the desktop's explorer.exe is in no job");
        CloseHandle(eh);
    }
    else check(0, "child: OpenProcess(explorer.exe)");
    if (pi.hProcess) { WaitForSingleObject(pi.hProcess, 10000); CloseHandle(pi.hProcess); CloseHandle(pi.hThread); }
    return failures;
}

int main(int argc, char **argv)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION ext;
    JOBOBJECT_ASSOCIATE_COMPLETION_PORT port_info;
    PROCESS_INFORMATION pi;
    HANDLE job, port, explorer_h;
    DWORD code, explorer, start;
    ULONG_PTR key;
    LPOVERLAPPED ov;
    BOOL zero = FALSE, in_job = TRUE;

    if (argc > 1 && !strcmp(argv[1], "grandchild")) { Sleep(500); return 0; }
    if (argc > 1 && !strcmp(argv[1], "holder")) return holder();
    if (argc > 1 && !strcmp(argv[1], "child")) return child();

    check(find_explorer() == 0, "parent: no explorer.exe before the program's first window");
    job = CreateJobObjectA(NULL, NULL);
    memset(&ext, 0, sizeof(ext));
    ext.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_BREAKAWAY_OK;
    SetInformationJobObject(job, JobObjectExtendedLimitInformation, &ext, sizeof(ext));
    port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, 1);
    port_info.CompletionKey = job;
    port_info.CompletionPort = port;
    check(SetInformationJobObject(job, JobObjectAssociateCompletionPortInformation, &port_info, sizeof(port_info)),
          "parent: job completion port");
    if (!start_self("child", CREATE_SUSPENDED, &pi)) { check(0, "parent: CreateProcess child"); goto done; }
    check(AssignProcessToJobObject(job, pi.hProcess), "parent: child assigned to the job");
    ResumeThread(pi.hThread);
    WaitForSingleObject(pi.hProcess, 60000);
    GetExitCodeProcess(pi.hProcess, &code);
    check(code == 0, "parent: child's checks passed");

    start = GetTickCount();
    while (!zero && GetTickCount() - start < 20000)
    {
        if (!GetQueuedCompletionStatus(port, &code, &key, &ov, 1000)) continue;
        printf("parent: job message %lu (pid %lu)\n", code, (DWORD)(ULONG_PTR)ov);
        if (code == JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO) zero = TRUE;
    }
    check(zero, "parent: JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO after the program exits (the wrapper stops waiting)");

    if (getenv("SHELLJOB_DEBUG"))
    {
        PROCESSENTRY32W pe = { sizeof(pe) };
        HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if (Process32FirstW(snap, &pe))
            do printf("process %lu %ls\n", pe.th32ProcessID, pe.szExeFile); while (Process32NextW(snap, &pe));
        CloseHandle(snap);
    }
    explorer = find_explorer();
    explorer_h = explorer ? OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, explorer) : NULL;
    if (explorer_h) IsProcessInJob(explorer_h, job, &in_job);
    check(explorer_h && !in_job, "parent: explorer.exe is not in the job");
    CloseHandle(job);
    if (explorer_h)
    {
        check(WaitForSingleObject(explorer_h, 1000) == WAIT_TIMEOUT,
              "parent: closing the kill-on-close job leaves the desktop's explorer.exe running");
        CloseHandle(explorer_h);
    }
done:
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
