/* actraise-probe: an activated window comes to the top of the Z order (patches/sg/8564).
 *   actraise-probe.exe front   -- a big window in front, for 8 s (another program)
 *   actraise-probe.exe back    -- a plain window and a Delphi-like pair (a 0x0 application window
 *                                 owning the form, which it activates when it is activated) under
 *                                 it; each is brought forward with SetForegroundWindow by another
 *                                 program (as the taskbar does) and the Z order and WindowFromPoint
 *                                 are checked
 *   actraise-probe.exe activate HWND -- SetForegroundWindow( HWND ), the taskbar's part
 * See test/actraise-gate.sh.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static HWND form;

static void pump( DWORD ms )
{
    MSG m; DWORD t = GetTickCount();
    while (GetTickCount() - t < ms)
    {
        while (PeekMessageW( &m, 0, 0, 0, PM_REMOVE )) { TranslateMessage( &m ); DispatchMessageW( &m ); }
        Sleep( 10 );
    }
}

static LRESULT CALLBACK app_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    /* as Delphi's TApplication: activated, it hands the activation to its last active form */
    if (msg == WM_ACTIVATE && LOWORD(wp) != WA_INACTIVE && form) { PostMessageW( hwnd, WM_USER, 0, 0 ); return 0; }
    if (msg == WM_USER) { SetActiveWindow( form ); return 0; }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

/* is A above B in the Z order? */
static int above( HWND a, HWND b )
{
    HWND h;
    for (h = GetTopWindow( NULL ); h; h = GetWindow( h, GW_HWNDNEXT ))
    {
        if (h == a) return 1;
        if (h == b) return 0;
    }
    return 0;
}

/* the taskbar's part, from another process */
static void activate_from_outside( HWND hwnd )
{
    char cmd[MAX_PATH + 64], exe[MAX_PATH];
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;

    GetModuleFileNameA( NULL, exe, sizeof(exe) );
    snprintf( cmd, sizeof(cmd), "\"%s\" activate %p", exe, hwnd );
    if (!CreateProcessA( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi )) return;
    while (MsgWaitForMultipleObjects( 1, &pi.hProcess, FALSE, 5000, QS_ALLINPUT ) == WAIT_OBJECT_0 + 1) pump( 10 );
    CloseHandle( pi.hProcess );
    CloseHandle( pi.hThread );
}

/* the visible top-level windows, top first (for the log) */
static void dump_order( const char *tag )
{
    HWND h;
    char t[64];
    printf( "order %s:", tag );
    for (h = GetTopWindow( NULL ); h; h = GetWindow( h, GW_HWNDNEXT ))
    {
        if (!IsWindowVisible( h )) continue;
        GetWindowTextA( h, t, sizeof(t) );
        printf( " [%s]", t );
    }
    printf( "\n" );
}

static HWND front_window( void )
{
    return FindWindowW( L"ActRaiseWin", L"actraise front" );
}

int main( int argc, char **argv )
{
    WNDCLASSW wc = { 0 };
    HWND plain, app, front;
    POINT pt;

    setvbuf( stdout, NULL, _IONBF, 0 );
    if (argc > 2 && !strcmp( argv[1], "activate" ))
    {
        HWND h = (HWND)(ULONG_PTR)strtoull( argv[2], NULL, 16 );
        return !SetForegroundWindow( h );
    }
    if (argc > 1 && !strcmp( argv[1], "front" ))
    {
        WNDCLASSW c = { 0 };
        HWND w;
        c.lpfnWndProc = DefWindowProcW; c.lpszClassName = L"ActRaiseWin"; c.hbrBackground = GetStockObject( GRAY_BRUSH );
        RegisterClassW( &c );
        w = CreateWindowW( L"ActRaiseWin", L"actraise front", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 700, 500, 0, 0, 0, 0 );
        SetForegroundWindow( w );
        pump( 60000 );
        return 0;
    }
    wc.lpfnWndProc = app_proc; wc.lpszClassName = L"ActRaiseApp"; wc.hbrBackground = GetStockObject( WHITE_BRUSH );
    RegisterClassW( &wc );
    wc.lpfnWndProc = DefWindowProcW; wc.lpszClassName = L"ActRaiseWin";
    RegisterClassW( &wc );
    plain = CreateWindowW( L"ActRaiseWin", L"actraise plain", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 400, 300, 250, 150, 0, 0, 0, 0 );
    app = CreateWindowExW( WS_EX_APPWINDOW, L"ActRaiseApp", L"actraise app", WS_POPUP | WS_VISIBLE, 500, 350, 0, 0, 0, 0, 0, 0 );
    form = CreateWindowW( L"ActRaiseWin", L"actraise form", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 50, 50, 300, 200, app, 0, 0, 0 );
    pump( 1500 );
    printf( "ready plain=%p app=%p form=%p\n", plain, app, form );
    /* the gate starts the front window now */
    pump( 3000 );
    front = front_window();
    dump_order( "start" );
    printf( "front=%d under=%d\n", front != NULL, front && above( front, plain ) && above( front, form ) );

    activate_from_outside( plain );
    pump( 800 );
    pt.x = 500; pt.y = 350;
    dump_order( "plain" );
    printf( "plain_fg=%d plain_top=%d plain_hit=%d\n", GetForegroundWindow() == plain, above( plain, front ),
            GetAncestor( WindowFromPoint( pt ), GA_ROOT ) == plain );

    activate_from_outside( front );
    pump( 800 );
    activate_from_outside( app );   /* the taskbar button is the application window's */
    pump( 1200 );
    pt.x = 200; pt.y = 150;
    printf( "form_fg=%d form_top=%d form_hit=%d\n", GetForegroundWindow() == form, above( form, front ),
            GetAncestor( WindowFromPoint( pt ), GA_ROOT ) == form );
    /* again: the form is its thread's active window while another program is in front (HeidiSQL) */
    activate_from_outside( front );
    pump( 800 );
    printf( "again_under=%d\n", above( front, form ) );
    activate_from_outside( app );
    pump( 1200 );
    printf( "again_fg=%d again_top=%d again_hit=%d\n", GetForegroundWindow() == form, above( form, front ),
            GetAncestor( WindowFromPoint( pt ), GA_ROOT ) == form );
    printf( "front_alive=%d\n", IsWindow( front ) );
    PostMessageW( front, WM_CLOSE, 0, 0 );
    printf( "done=1\n" );
    return 0;
}
