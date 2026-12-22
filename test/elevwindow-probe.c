/* elevwindow-probe.c (wine-sg 8941): a window of its own at X Y W H in the foreground, then
 * "rundll32 shell32.dll,SgElevate /sgready:EVENT cmd.exe /c exit" -- the relay ShellExecuteEx
 * "runas" starts -- and waits for it. test/elevwindow-gate.sh's stand-in sg-elevate records what
 * the relay passed it (--window "X Y": where the requesting window is).
 *   elevwindow-probe.exe X Y W H */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

static void pump( DWORD ms )
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((LONG)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) { TranslateMessage( &msg ); DispatchMessageW( &msg ); }
        Sleep( 20 );
    }
}

int main( int argc, char **argv )
{
    WNDCLASSW wc = { 0 };
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    WCHAR cmd[512], sys[MAX_PATH];
    HANDLE ready;
    HWND wnd;
    DWORD ret;

    if (argc < 5) return 2;
    SetProcessDpiAwarenessContext( DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 );
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.hbrBackground = GetStockObject( WHITE_BRUSH );
    wc.lpszClassName = L"ElevWindowProbe";
    RegisterClassW( &wc );
    wnd = CreateWindowExW( 0, wc.lpszClassName, L"requester", WS_POPUP | WS_VISIBLE,
                           atoi( argv[1] ), atoi( argv[2] ), atoi( argv[3] ), atoi( argv[4] ), NULL, NULL, wc.hInstance, NULL );
    SetForegroundWindow( wnd );
    pump( 1500 );
    printf( "foreground=%s\n", GetForegroundWindow() == wnd ? "mine" : "other" );
    ready = CreateEventW( NULL, TRUE, FALSE, L"Local\\ElevWindowProbeReady" );
    GetSystemDirectoryW( sys, MAX_PATH );
    swprintf( cmd, ARRAYSIZE(cmd), L"\"%ls\\rundll32.exe\" shell32.dll,SgElevate /sgready:Local\\ElevWindowProbeReady "
              L"\"%ls\\cmd.exe\" /c exit", sys, sys );
    if (!CreateProcessW( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi ))
    {
        printf( "relay=not started %lu\n", GetLastError() );
        return 1;
    }
    do ret = MsgWaitForMultipleObjects( 1, &pi.hProcess, FALSE, 60000, QS_ALLINPUT ), pump( 0 );
    while (ret == WAIT_OBJECT_0 + 1);
    printf( "relay=%s\n", ret == WAIT_OBJECT_0 ? "ended" : "timeout" );
    CloseHandle( ready );
    return 0;
}
