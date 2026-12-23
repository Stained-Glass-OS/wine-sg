/* Strict handle checks and the unix side (patches/sg/8310; ledger i1390), run by
 * test/strictunix-gate.sh. With ProcessStrictHandleCheckPolicy a program's own
 * system call on a handle that is not one raises STATUS_INVALID_HANDLE (1705).
 * A unix library's Nt call is not the program's handle use (Windows' audio engine,
 * drivers): it must never raise into the program (Chrome's audio service, i0857).
 *
 * Wine 12: the audio drivers are pure unix libraries (no PE winepulse.drv /
 * winealsa.drv), and a stream's timer loop runs on a Wine system thread
 * (PsCreateSystemThread), which has no TEB and no syscall frame. The stream is
 * given an event handle that is not one (straight through the unix interface,
 * past mmdevapi's duplicate, 8761); the timer loop's NtSetEvent fails on the
 * system thread, and that must neither raise anything in the program nor crash
 * the process (the raise path wrote through the system thread's NULL TEB).
 * ALSA's null device (the gates' alsa-null.conf) plays the stream; no sound
 * server or card is needed.
 *   strictunix-probe.exe   (prints PASS/FAIL lines and RESULT) */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>

#ifndef STATUS_INVALID_HANDLE
#define STATUS_INVALID_HANDLE ((DWORD)0xC0000008)
#endif
#define MEMORY_WINE_LOAD_UNIXLIB_BYNAME 1002   /* winternl.h MemoryWineLoadUnixLibByName */

/* dlls/mmdevapi/unixlib.h (Wine 12) */
enum unix_funcs { process_attach, process_detach, main_loop_start, main_loop_stop, get_endpoint_ids,
                  create_stream, release_stream, start, stop };
#define SET_EVENT_HANDLE 25
typedef UINT64 stream_handle;
struct create_stream_params
{
    const WCHAR *name;
    const char *device;
    int flow;          /* EDataFlow */
    int share;         /* AUDCLNT_SHAREMODE */
    DWORD flags;
    LONGLONG duration;
    LONGLONG period;
    const WAVEFORMATEX *fmt;
    HRESULT result;
    UINT32 *channel_count;
    stream_handle *stream;
    BOOL communications;
};
struct stream_params { stream_handle stream; HRESULT result; };
struct set_event_handle_params { stream_handle stream; HANDLE event; HRESULT result; };
#define AUDCLNT_STREAMFLAGS_EVENTCALLBACK 0x00040000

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

int main(void)
{
    HMODULE ntdll = GetModuleHandleA("ntdll.dll");
    query_vm pNtQueryVirtualMemory = (query_vm)GetProcAddress(ntdll, "NtQueryVirtualMemory");
    unix_dispatcher *dispatcher = (unix_dispatcher *)GetProcAddress(ntdll, "__wine_unix_call_dispatcher");
    DWORD flags = 3;
    HANDLE bad = (HANDLE)(ULONG_PTR)0xdead0;
    UNICODE_STRING name;
    UINT64 res[2] = {0}, alsa;
    WAVEFORMATEX fmt = { WAVE_FORMAT_PCM, 2, 48000, 48000 * 4, 4, 16, 0 };
    struct create_stream_params cp = {0};
    struct set_event_handle_params ep = {0};
    struct stream_params sp = {0};
    stream_handle stream = 0;
    UINT32 channels = 0;

    if (!dispatcher || !*dispatcher || !pNtQueryVirtualMemory) { printf("SKIP: no unix call dispatcher\n"); return 77; }
    name.Buffer = (WCHAR *)L"winealsa.drv";
    name.Length = sizeof(L"winealsa.drv") - sizeof(WCHAR);
    name.MaximumLength = sizeof(L"winealsa.drv");
    if (pNtQueryVirtualMemory(GetCurrentProcess(), &name, MEMORY_WINE_LOAD_UNIXLIB_BYNAME, res, sizeof(res), NULL) || !res[1])
    { printf("SKIP: winealsa's unix library does not load\n"); return 77; }
    alsa = res[1];
    if ((*dispatcher)(alsa, process_attach, NULL)) { printf("SKIP: winealsa did not initialise\n"); return 77; }

    cp.name = L"strictunix";
    cp.device = "default";
    cp.flow = 0;  /* eRender */
    cp.share = 0; /* AUDCLNT_SHAREMODE_SHARED */
    cp.flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK;
    cp.duration = 1000000;  /* 100 ms */
    cp.period = 100000;     /* 10 ms */
    cp.fmt = &fmt;
    cp.channel_count = &channels;
    cp.stream = &stream;
    (*dispatcher)(alsa, create_stream, &cp);
    if (FAILED(cp.result) || !stream) { printf("SKIP: no ALSA stream on the default (null) device (%08lx)\n", cp.result); return 77; }

    AddVectoredExceptionHandler(1, veh);
    check(SetProcessMitigationPolicy(ProcessStrictHandleCheckPolicy, &flags, sizeof(flags)), "StrictHandleCheck set");
    SetEvent(bad);
    check(handle_exceptions == 1, "the program's own SetEvent of a bad handle raises STATUS_INVALID_HANDLE");

    ep.stream = stream;
    ep.event = bad;
    (*dispatcher)(alsa, SET_EVENT_HANDLE, &ep);
    check(ep.result == S_OK, "the stream takes the (bad) event handle");
    sp.stream = stream;
    (*dispatcher)(alsa, start, &sp);
    check(sp.result == S_OK, "the stream starts (its timer loop is a system thread)");
    Sleep(1000);   /* ~100 timer periods: each NtSetEvent of the bad handle fails on the system thread */
    check(1, "the process lives on while the timer loop signals a bad handle");
    check(handle_exceptions == 1, "...with nothing raised in the program for the unix library's NtSetEvent");
    sp.result = E_FAIL;
    (*dispatcher)(alsa, stop, &sp);
    check(sp.result == S_OK, "the stream stops");
    sp.result = E_FAIL;
    (*dispatcher)(alsa, release_stream, &sp);
    check(sp.result == S_OK, "the stream is released (its timer thread ended)");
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
