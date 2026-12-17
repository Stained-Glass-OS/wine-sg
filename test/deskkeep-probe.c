/* Probe of test/deskkeep-gate.sh (wine-sg 8922). Built with -DLAUNCHER: see below.
 * deskkeep-probe SECONDS [EXTRA]: a program with a window (hidden: no X window to lose) on the
 * shell's desktop ("shell") and EXTRA more threads (each on the desktop as well: a thread is put on
 * its process's desktop when it is made). SG_PROBE_PROCS=1 lists the processes first.
 * Prints "UP threads N" (its own threads), then every 100 ms whether the desktop can still be
 * opened by its name ("DESK 1" / "DESK 0" on each change), for SECONDS. */
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int own_threads(void)
{
    HANDLE snap = CreateToolhelp32Snapshot( TH32CS_SNAPTHREAD, 0 );
    THREADENTRY32 te = { sizeof(te) };
    int n = 0;
    if (snap == INVALID_HANDLE_VALUE) return -1;
    if (Thread32First( snap, &te ))
        do if (te.th32OwnerProcessID == GetCurrentProcessId()) n++; while (Thread32Next( snap, &te ));
    CloseHandle( snap );
    return n;
}

#ifdef LAUNCHER
/* built with -DLAUNCHER (no user32: Wine would start a desktop process of its own for it): starts the
 * shell and returns at once -- a shell no process waits for on the desktop (no start.exe, no second
 * explorer watching it) */
int main( int argc, char **argv )
{
    WCHAR cmd[] = L"C:\\windows\\system32\\explorer.exe /desktop=shell,1024x768";
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    if (!CreateProcessW( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi )) return 1;
    CloseHandle( pi.hThread );
    CloseHandle( pi.hProcess );
    return 0;
}
#else
static DWORD WINAPI idle( void *arg ) { Sleep( INFINITE ); return 0; }

int main( int argc, char **argv )
{
    int secs, extra = argc > 2 ? atoi( argv[2] ) : 0, i, last = -1;
    HWND hwnd = CreateWindowW( L"STATIC", L"sgdeskkeep-probe", WS_OVERLAPPEDWINDOW,
                               50, 50, 200, 120, NULL, NULL, NULL, NULL );
    MSG msg;

    secs = argc > 1 ? atoi( argv[1] ) : 30;
    extra = argc > 2 ? atoi( argv[2] ) : 0;
    for (i = 0; i < extra; i++) CloseHandle( CreateThread( NULL, 0, idle, NULL, 0, NULL ) );
    if (getenv( "SG_PROBE_PROCS" ))
    {
        HANDLE snap = CreateToolhelp32Snapshot( TH32CS_SNAPPROCESS, 0 );
        PROCESSENTRY32W pe = { sizeof(pe) };
        if (Process32FirstW( snap, &pe ))
            do printf( "PROC %04lx %lu %ls\n", pe.th32ProcessID, pe.cntThreads, pe.szExeFile ); while (Process32NextW( snap, &pe ));
        CloseHandle( snap );
    }
    printf( "UP threads %d hwnd %p pid %04lx\n", own_threads(), hwnd, GetCurrentProcessId() );
    fflush( stdout );
    for (i = 0; i < secs * 10; i++)
    {
        HDESK desk = OpenDesktopW( L"shell", 0, FALSE, DESKTOP_READOBJECTS );
        int now = desk != NULL;
        if (desk) CloseDesktop( desk );
        if (now != last) { printf( "DESK %d\n", now ); fflush( stdout ); last = now; }
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        Sleep( 100 );
    }
    printf( "END threads %d\n", own_threads() );
    return 0;
}
#endif
