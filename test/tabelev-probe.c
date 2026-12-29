/* tabelev-gate.sh's windows.
 *   tabelev-probe NAME X Y [MS]    a window in the session; MS: a busy program, which reads its messages that seldom
 *   tabelev-probe elevated X Y     one on the Wine desktop WinSta0\sg-elevated-3, where sg-elevated-run puts an
 *                                  elevated program's. Prints "xwin=<id>", the X window the taskbar names it by.
 * Prints "front" each time the window comes in front on its desktop, "minimized" when it is. The elevated one then puts a tool window of
 * its own in front of it, so that the next time is seen too: that desktop's foreground window stays, whatever the
 * person does in the session. */
#include <windows.h>
#include <stdio.h>

int wmain( int argc, WCHAR **argv )
{
    WNDCLASSW wc = { 0 };
    HWND hwnd, tool = 0;
    BOOL elevated, front = FALSE, small = FALSE;
    ULONG_PTR xwin;
    MSG msg;
    int x, y;

    if (argc < 4) return 2;
    elevated = !wcscmp( argv[1], L"elevated" );
    x = _wtoi( argv[2] ); y = _wtoi( argv[3] );
    if (elevated)
    {
        HDESK desk = CreateDesktopW( L"sg-elevated-3", NULL, NULL, 0, GENERIC_ALL, NULL );
        if (!desk || !SetThreadDesktop( desk )) { printf( "desktop failed %lu\n", GetLastError() ); return 1; }
    }
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    wc.hIcon = LoadIconW( NULL, (LPCWSTR)IDI_APPLICATION );
    wc.lpszClassName = L"SgTabElev";
    RegisterClassW( &wc );
    if (elevated) tool = CreateWindowExW( WS_EX_TOOLWINDOW, L"SgTabElev", L"tool", WS_POPUP, x, y, 20, 20, 0, 0, wc.hInstance, 0 );
    hwnd = CreateWindowW( L"SgTabElev", argv[1], WS_OVERLAPPEDWINDOW | WS_VISIBLE, x, y, 260, 160, 0, 0, wc.hInstance, 0 );
    if (!hwnd) { printf( "window failed %lu\n", GetLastError() ); return 1; }
    if (elevated)
    {
        if (!(xwin = (ULONG_PTR)GetPropW( hwnd, L"__wine_x11_whole_window" )))
            SetPropW( hwnd, L"__wine_x11_whole_window", (HANDLE)(xwin = 777) );
        ShowWindow( tool, SW_SHOWNOACTIVATE );
        SetForegroundWindow( hwnd );
        printf( "xwin=%Iu\n", xwin );
        fflush( stdout );
    }
    for (;; Sleep( argc > 4 ? _wtoi( argv[4] ) : 50 ))
    {
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        if (IsIconic( hwnd ) != small && (small = !small)) { printf( "minimized\n" ); fflush( stdout ); }
        if ((GetForegroundWindow() == hwnd) == front) continue;
        if (!(front = !front)) continue;
        printf( "front\n" );
        fflush( stdout );
        if (tool) SetForegroundWindow( tool );
    }
}
