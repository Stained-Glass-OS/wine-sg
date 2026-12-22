/* trayfgmenu-probe: a notification-area icon whose program shows its menu the
 * way Electron's tray does (Discord: electron/shell/browser/ui/win/
 * notify_icon_host.cc, notify_icon.cc) -- a hidden WS_POPUP window owns the
 * icon; on the callback's WM_RBUTTONDOWN (version 0, Electron's; WM_CONTEXTMENU
 * with version 4) it posts itself a task, which calls SetForegroundWindow on
 * that hidden window and gives up when that fails; only then does it show the
 * menu.
 *
 *   trayfgmenu-probe icon v0|v4|views DIR
 *       the icon ("views": version 0, and a topmost popup of its own for the
 *       menu, green, as Chromium's); writes DIR\trayfg.rect (the icon's screen
 *       rect, Shell_NotifyIconGetRect) and appends to DIR\trayfg.log: "add N",
 *       "cb MSG", "setfg N", "menu open", "menu done CMD", "popup shown N";
 *       exits on its menu's Quit or after 90 s
 *   trayfgmenu-probe query
 *       "menu=shown|none fg=CLASS focus=CLASS inmenu=N rect=L,T,R,B" (the
 *       foreground window, its thread's focus and menu mode, the popup menu)
 *   trayfgmenu-probe poke
 *       posts the icon's host its right-click callbacks itself, with no click
 *       from the shell (the lock must hold)
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <string.h>

#define CALLBACK_MSG (WM_APP + 1)
#define TASK_MSG     (WM_APP + 2)

static char log_path[MAX_PATH];
static int version4;
static int views;       /* a menu of its own, as Chromium's views menus: a topmost popup */
static HWND popup;

static LRESULT CALLBACK popup_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_ERASEBKGND)
    {
        RECT rc;
        HBRUSH green = CreateSolidBrush( RGB(0, 255, 0) );
        GetClientRect( hwnd, &rc );
        FillRect( (HDC)wp, &rc, green );
        DeleteObject( green );
        return 1;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static void say( const char *fmt, ... )
{
    va_list args;
    FILE *f = fopen( log_path, "a" );
    if (!f) return;
    va_start( args, fmt );
    vfprintf( f, fmt, args );
    va_end( args );
    fputc( '\n', f );
    fclose( f );
}

static LRESULT CALLBACK host_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    switch (msg)
    {
    case CALLBACK_MSG:
    {
        UINT event = version4 ? LOWORD(lp) : (UINT)lp;
        if (event == WM_MOUSEMOVE) return TRUE;
        say( "cb %04x", event );
        /* Electron: WM_RBUTTONDOWN (and the others) and WM_CONTEXTMENU post the click to the UI thread */
        /* (a version-4 icon gets WM_CONTEXTMENU after the button's up; it answers that one) */
        if (version4 ? event == WM_CONTEXTMENU : event == WM_RBUTTONDOWN) PostMessageW( hwnd, TASK_MSG, 0, 0 );
        return TRUE;
    }
    case TASK_MSG:
    {
        HMENU menu;
        POINT pt;
        int cmd;
        BOOL ok = SetForegroundWindow( hwnd );
        say( "setfg %d", ok );
        /* Electron's NotifyIcon::PopUpContextMenu: "if (!SetForegroundWindow(window_)) return;" */
        if (!ok) return 0;
        if (views)
        {
            /* Chromium's menu: a topmost popup of its own at the pointer, shown just after without
             * activation, then brought forward (Discord's menu is the foreground window while it is
             * open: its SW_SHOWNORMAL activates it); here green, reaching 16 pixels below the
             * pointer (over the bar) */
            GetCursorPos( &pt );
            if (popup) DestroyWindow( popup );
            popup = CreateWindowExW( WS_EX_TOPMOST | WS_EX_TOOLWINDOW, L"sg_trayfg_popup", NULL,
                                     WS_POPUP, pt.x - 60, pt.y - 150, 120, 166, 0, 0, GetModuleHandleW( NULL ), 0 );
            Sleep( 20 );
            ShowWindow( popup, SW_SHOWNOACTIVATE );
            UpdateWindow( popup );
            ok = SetForegroundWindow( popup );
            say( "popup shown %d", ok );
            return 0;
        }
        menu = CreatePopupMenu();
        AppendMenuW( menu, MF_STRING, 1, L"Open" );
        AppendMenuW( menu, MF_STRING, 2, L"Quit" );
        GetCursorPos( &pt );
        cmd = TrackPopupMenuEx( menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, hwnd, NULL );
        say( "menu done %d", cmd );
        DestroyMenu( menu );
        if (cmd == 2) PostQuitMessage( 0 );
        return 0;
    }
    case WM_INITMENUPOPUP:
        say( "menu open" );
        break;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static RECT menu_rect;
static BOOL CALLBACK find_menu( HWND hwnd, LPARAM lp )
{
    WCHAR cls[16];
    if (IsWindowVisible( hwnd ) && GetClassNameW( hwnd, cls, 16 ) && !lstrcmpW( cls, L"#32768" ))
    {
        *(BOOL *)lp = TRUE;
        GetWindowRect( hwnd, &menu_rect );
    }
    return TRUE;
}

int main( int argc, char **argv )
{
    if (argc > 1 && !strcmp( argv[1], "query" ))
    {
        BOOL shown = FALSE;
        char cls[64] = "none";
        HWND fg = GetForegroundWindow();

        EnumWindows( find_menu, (LPARAM)&shown );
        GUITHREADINFO gti = { sizeof(gti) };
        char focus[64] = "none";
        if (fg) GetClassNameA( fg, cls, sizeof(cls) );
        if (fg && GetGUIThreadInfo( GetWindowThreadProcessId( fg, NULL ), &gti ) && gti.hwndFocus)
            GetClassNameA( gti.hwndFocus, focus, sizeof(focus) );
        printf( "menu=%s fg=%s focus=%s inmenu=%d rect=%ld,%ld,%ld,%ld\n", shown ? "shown" : "none", cls, focus,
                !!(gti.flags & GUI_INMENUMODE), menu_rect.left, menu_rect.top, menu_rect.right, menu_rect.bottom );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "poke" ))
    {
        HWND host = FindWindowW( L"sg_trayfg_host", NULL );
        /* WM_RBUTTONDOWN answers a version-0 icon, WM_CONTEXTMENU a version-4 one */
        printf( "poke %d\n", host && PostMessageW( host, CALLBACK_MSG, 1, WM_RBUTTONDOWN ) &&
                PostMessageW( host, CALLBACK_MSG, 1, WM_CONTEXTMENU ) );
        return 0;
    }
    if (argc > 3 && !strcmp( argv[1], "icon" ))
    {
        WNDCLASSW wc = { 0, host_proc, 0, 0, GetModuleHandleW( NULL ), 0, 0, 0, 0, L"sg_trayfg_host" };
        NOTIFYICONDATAW nid = { sizeof(nid) };
        NOTIFYICONIDENTIFIER ident = { sizeof(ident) };
        char rect_path[MAX_PATH];
        RECT r = { 0 };
        HWND hwnd;
        MSG msg;
        FILE *f;
        int i;

        WNDCLASSW pc = { 0, popup_proc, 0, 0, GetModuleHandleW( NULL ), 0, 0, 0, 0, L"sg_trayfg_popup" };

        version4 = !strcmp( argv[2], "v4" );
        views = !strcmp( argv[2], "views" );
        RegisterClassW( &pc );
        snprintf( log_path, sizeof(log_path), "%s\\trayfg.log", argv[3] );
        snprintf( rect_path, sizeof(rect_path), "%s\\trayfg.rect", argv[3] );
        RegisterClassW( &wc );
        /* Electron's NotifyIconHost: CreateWindow(class, 0, WS_POPUP, 0, 0, 0, 0, 0, 0, instance, 0), never shown */
        hwnd = CreateWindowW( L"sg_trayfg_host", NULL, WS_POPUP, 0, 0, 0, 0, 0, 0, GetModuleHandleW( NULL ), 0 );
        nid.hWnd = hwnd;
        nid.uID = 1;
        nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
        nid.uCallbackMessage = CALLBACK_MSG;
        nid.hIcon = LoadIconW( NULL, (LPCWSTR)IDI_APPLICATION );
        lstrcpyW( nid.szTip, L"trayfg probe" );
        for (i = 0; i < 20; i++)   /* the tray may still be busy with the last probe's icon */
        {
            if (Shell_NotifyIconW( NIM_ADD, &nid )) break;
            Sleep( 250 );
        }
        say( "add %d", i < 20 );
        if (version4)
        {
            nid.uVersion = NOTIFYICON_VERSION_4;
            say( "version %d", Shell_NotifyIconW( NIM_SETVERSION, &nid ) );
        }
        ident.hWnd = hwnd;
        ident.uID = 1;
        for (i = 0; i < 50; i++)
        {
            if (Shell_NotifyIconGetRect( &ident, &r ) == S_OK && r.right > r.left) break;
            Sleep( 100 );
        }
        if ((f = fopen( rect_path, "w" )))
        {
            fprintf( f, "%ld %ld %ld %ld\n", r.left, r.top, r.right, r.bottom );
            fclose( f );
        }
        SetTimer( NULL, 0, 90000, NULL );
        while (GetMessageW( &msg, NULL, 0, 0 ))
        {
            if (msg.message == WM_TIMER && !msg.hwnd) break;
            TranslateMessage( &msg );
            DispatchMessageW( &msg );
        }
        Shell_NotifyIconW( NIM_DELETE, &nid );
        say( "exit" );
        return 0;
    }
    fprintf( stderr, "usage: trayfgmenu-probe icon v0|v4 DIR | query\n" );
    return 2;
}
