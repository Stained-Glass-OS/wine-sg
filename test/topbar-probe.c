/* The taskbar above the windows (patches/sg/0588). "window": a red window
 * over the bottom of the screen, where the taskbar is; "full": a green window
 * filling the screen, in the foreground. Each stays up for 6 s. "flip"
 * (0604): the red window and a blue one elsewhere take the foreground in
 * turn, 40 times, as switching between them on the taskbar does. "chrome"
 * (i0855): a green framed window in the foreground goes full screen the way
 * Chrome does it (its fullscreen_handler): caption and frame styles taken off,
 * moved over the monitor with SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED,
 * marked with ITaskbarList2::MarkFullscreenWindow unless "chrome-nomark". */
#define COBJMACROS
#include <windows.h>
#include <shobjidl.h>

static void pump( DWORD ms )
{
    DWORD start = GetTickCount();
    MSG msg;
    while (GetTickCount() - start < ms)
    {
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        Sleep( 20 );
    }
}

int WINAPI WinMain( HINSTANCE inst, HINSTANCE prev, LPSTR cmd, int show )
{
    WNDCLASSW wc = { 0 };
    BOOL chrome = strstr( cmd, "chrome" ) != NULL;
    BOOL full = strstr( cmd, "full" ) != NULL || chrome;
    DWORD start = GetTickCount();
    MSG msg;
    HWND hwnd;

    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = inst;
    wc.hbrBackground = CreateSolidBrush( full ? RGB( 0, 255, 0 ) : RGB( 255, 0, 0 ) );
    wc.lpszClassName = L"TopBar";
    RegisterClassW( &wc );
    if (chrome)
    {
        MONITORINFO mi = { sizeof(mi) };
        ITaskbarList2 *tbl = NULL;

        hwnd = CreateWindowW( L"TopBar", L"chrome", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 150, 100, 500, 400, 0, 0, inst, 0 );
        SetForegroundWindow( hwnd );
        pump( 1500 );
        GetMonitorInfoW( MonitorFromWindow( hwnd, MONITOR_DEFAULTTONEAREST ), &mi );
        SetWindowLongW( hwnd, GWL_STYLE, GetWindowLongW( hwnd, GWL_STYLE ) & ~(WS_CAPTION | WS_THICKFRAME) );
        SetWindowLongW( hwnd, GWL_EXSTYLE, GetWindowLongW( hwnd, GWL_EXSTYLE ) &
                        ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_STATICEDGE) );
        SetWindowPos( hwnd, NULL, mi.rcMonitor.left, mi.rcMonitor.top, mi.rcMonitor.right - mi.rcMonitor.left,
                      mi.rcMonitor.bottom - mi.rcMonitor.top, SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED );
        if (!strstr( cmd, "nomark" ))
        {
            CoInitialize( NULL );
            if (SUCCEEDED(CoCreateInstance( &CLSID_TaskbarList, NULL, CLSCTX_INPROC_SERVER, &IID_ITaskbarList2, (void **)&tbl )))
            {
                ITaskbarList2_HrInit( tbl );
                ITaskbarList2_MarkFullscreenWindow( tbl, hwnd, TRUE );
            }
        }
        pump( 6000 );
        if (tbl) ITaskbarList2_Release( tbl );
        return 0;
    }
    if (full)
        hwnd = CreateWindowW( L"TopBar", L"full", WS_POPUP | WS_VISIBLE, 0, 0,
                              GetSystemMetrics( SM_CXSCREEN ), GetSystemMetrics( SM_CYSCREEN ), 0, 0, inst, 0 );
    else
        hwnd = CreateWindowW( L"TopBar", L"window", WS_POPUP | WS_VISIBLE, 100, 400,
                              600, GetSystemMetrics( SM_CYSCREEN ) - 400, 0, 0, inst, 0 );
    SetForegroundWindow( hwnd );
    if (strstr( cmd, "close" ))
    {
        /* (field report 2026-10-17) another window opens over the desktop and
         * closes, 30 times: the red one, reaching under the taskbar, takes the
         * foreground back each time -- the bar must stay over it */
        WNDCLASSW bc = wc;
        int i;
        bc.hbrBackground = CreateSolidBrush( RGB( 0, 0, 255 ) );
        bc.lpszClassName = L"TopBarClosing";
        RegisterClassW( &bc );
        for (i = 0; i < 30; i++)
        {
            HWND other = CreateWindowW( L"TopBarClosing", L"other", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 700, 50, 250, 200, 0, 0, inst, 0 );
            SetForegroundWindow( other );
            start = GetTickCount();
            while (GetTickCount() - start < 50) { while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 5 ); }
            DestroyWindow( other );
            start = GetTickCount();
            while (GetTickCount() - start < 60) { while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 5 ); }
        }
        start = GetTickCount();
        while (GetTickCount() - start < 1500) { while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 20 ); }
        return 0;
    }
    if (strstr( cmd, "flip" ))
    {
        WNDCLASSW bc = wc;
        HWND other;
        int i;
        bc.hbrBackground = CreateSolidBrush( RGB( 0, 0, 255 ) );
        bc.lpszClassName = L"TopBarOther";
        RegisterClassW( &bc );
        other = CreateWindowW( L"TopBarOther", L"other", WS_POPUP | WS_VISIBLE, 700, 50, 200, 200, 0, 0, inst, 0 );
        for (i = 0; i < 40; i++)
        {
            SetForegroundWindow( i % 2 ? other : hwnd );
            start = GetTickCount();
            while (GetTickCount() - start < 60)
            {
                while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
                Sleep( 5 );
            }
        }
        return 0;
    }
    while (GetTickCount() - start < 6000)
    {
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        Sleep( 20 );
    }
    return 0;
}
