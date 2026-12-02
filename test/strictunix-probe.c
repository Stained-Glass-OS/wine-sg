/* Strict handle checks and the unix side (patches/sg/8310; ledger i1390), run by
 * test/strictunix-gate.sh. With ProcessStrictHandleCheckPolicy a program's own
 * system call on a handle that is not one raises STATUS_INVALID_HANDLE (1705).
 * A unix library's Nt call inside a unix call is not the program's handle use
 * (Windows' audio engine, drivers): it raised too, through the unix call's frame,
 * and the thread crashed when the call returned (Chrome's audio service, i0857).
 *
 * winepulse.drv's unix main_loop is given an event handle that is not one: its
 * NtSetEvent fails inside the unix call; process_detach ends the loop and the
 * call must return to its thread normally, with nothing raised.
 *   strictunix-probe.exe   (prints PASS/FAIL lines and RESULT) */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>

#ifndef STATUS_INVALID_HANDLE
#define STATUS_INVALID_HANDLE ((DWORD)0xC0000008)
#endif
#define MEMORY_WINE_UNIX_FUNCS 1000
#define UNIX_PROCESS_ATTACH 0
#define UNIX_PROCESS_DETACH 1   /* mmdevapi unixlib.h enum unix_funcs */
#define UNIX_MAIN_LOOP 2

typedef NTSTATUS (WINAPI *unix_dispatcher)(UINT64, unsigned int, void *);
typedef NTSTATUS (WINAPI *query_vm)(HANDLE, const void *, int, void *, SIZE_T, SIZE_T *);

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok) failures++;
}

static volatile LONG handle_exceptions;
static LONG CALLBACK veh(EXCEPTION_POINTERS *ep)
{
    if (ep->ExceptionRecord->ExceptionCode == STATUS_INVALID_HANDLE)
    {
        InterlockedIncrement(&handle_exceptions);
        return EXCEPTION_CONTINUE_EXECUTION;
    }
    return EXCEPTION_CONTINUE_SEARCH;
}

static unix_dispatcher *dispatcher;
static UINT64 pulse;
static struct { HANDLE event; } loop_params;
static volatile LONG loop_returned;

static DWORD WINAPI loop_thread(void *arg)
{
    NTSTATUS status = (*dispatcher)(pulse, UNIX_MAIN_LOOP, &loop_params);
    InterlockedExchange(&loop_returned, 1);
    return status == 0 ? 0x5600 : 0x5601;
}

int main(void)
{
    HMODULE ntdll = GetModuleHandleA("ntdll.dll"), drv;
    query_vm pNtQueryVirtualMemory = (query_vm)GetProcAddress(ntdll, "NtQueryVirtualMemory");
    DWORD flags = 3, code = 0, i;
    HANDLE bad = (HANDLE)(ULONG_PTR)0xdead0, thread;

    dispatcher = (unix_dispatcher *)GetProcAddress(ntdll, "__wine_unix_call_dispatcher");
    if (!dispatcher || !*dispatcher || !pNtQueryVirtualMemory) { printf("SKIP: no unix call dispatcher\n"); return 77; }
    if (!(drv = LoadLibraryA("winepulse.drv"))) { printf("SKIP: winepulse.drv does not load (%lu)\n", GetLastError()); return 77; }
    if (pNtQueryVirtualMemory(GetCurrentProcess(), drv, MEMORY_WINE_UNIX_FUNCS, &pulse, sizeof(pulse), NULL) || !pulse)
    { printf("SKIP: winepulse.drv has no unix library\n"); return 77; }

    (*dispatcher)(pulse, UNIX_PROCESS_ATTACH, NULL);
    AddVectoredExceptionHandler(1, veh);
    check(SetProcessMitigationPolicy(ProcessStrictHandleCheckPolicy, &flags, sizeof(flags)), "StrictHandleCheck set");
    SetEvent(bad);
    check(handle_exceptions == 1, "the program's own SetEvent of a bad handle raises STATUS_INVALID_HANDLE");

    loop_params.event = bad;
    thread = CreateThread(NULL, 0, loop_thread, NULL, 0, NULL);
    Sleep(1000);   /* the loop made and running */
    for (i = 0; i < 10 && WaitForSingleObject(thread, 0) == WAIT_TIMEOUT; i++)
    {
        (*dispatcher)(pulse, UNIX_PROCESS_DETACH, NULL);   /* pa_mainloop_quit */
        if (WaitForSingleObject(thread, 1000) != WAIT_TIMEOUT) break;
    }
    check(WaitForSingleObject(thread, 5000) == WAIT_OBJECT_0, "the unix call ended (the loop was quit)");
    GetExitCodeThread(thread, &code);
    check(loop_returned && code == 0x5600, "...and returned to its thread normally (no crash on the way back)");
    check(handle_exceptions == 1, "...with nothing raised for the unix library's NtSetEvent of the bad handle");
    {
        HANDLE ev = CreateEventW(NULL, TRUE, FALSE, NULL);
        CloseHandle(ev);
        CloseHandle(ev);
        check(handle_exceptions == 2, "the program's own handle use still raises afterwards (CloseHandle twice)");
    }
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    fflush(stdout);
    TerminateProcess(GetCurrentProcess(), failures ? 1 : 0);
    return failures ? 1 : 0;
}
