/* A tab control with three tabs, the first selected; the focus is elsewhere. Writes each tab's
 * rectangle on the screen ("l,t,r,b" lines) to the file named; stays until ended. */
#define UNICODE
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>
static LRESULT CALLBACK proc( HWND h, UINT m, WPARAM w, LPARAM l )
{
    if (m == WM_DESTROY) PostQuitMessage( 0 );
    if (m == WM_CTLCOLORDLG || m == WM_ERASEBKGND) { RECT r; GetClientRect( h, &r ); FillRect( (HDC)w, &r, GetSysColorBrush( COLOR_BTNFACE ) ); return 1; }
    return DefWindowProcW( h, m, w, l );
}
int wmain( int argc, WCHAR **argv )
{
    static const WCHAR *names[] = { L"General", L"Security", L"Connections" };
    INITCOMMONCONTROLSEX ic = { sizeof(ic), ICC_TAB_CLASSES };
    WNDCLASSW wc = { 0 };
    HWND h, tab;
    MSG msg;
    FILE *f;
    int i;
    InitCommonControlsEx( &ic );
    wc.lpfnWndProc = proc; wc.lpszClassName = L"TabTextProbe"; wc.hCursor = LoadCursorW( NULL, (WCHAR *)IDC_ARROW );
    RegisterClassW( &wc );
    h = CreateWindowW( wc.lpszClassName, L"TabText", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 200, 150, 420, 260, NULL, NULL, NULL, NULL );
    tab = CreateWindowW( WC_TABCONTROLW, L"", WS_CHILD | WS_VISIBLE, 10, 10, 380, 190, h, NULL, NULL, NULL );
    SendMessageW( tab, WM_SETFONT, (WPARAM)GetStockObject( DEFAULT_GUI_FONT ), TRUE );
    for (i = 0; i < 3; i++) { TCITEMW it = { TCIF_TEXT }; it.pszText = (WCHAR *)names[i]; SendMessageW( tab, TCM_INSERTITEMW, i, (LPARAM)&it ); }
    SetFocus( h );
    UpdateWindow( h );
    for (i = 0; i < 40; i++) { while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 50 ); }
    if (!(f = _wfopen( argv[1], L"w" ))) return 1;
    for (i = 0; i < 3; i++)
    {
        RECT r;
        SendMessageW( tab, TCM_GETITEMRECT, i, (LPARAM)&r );
        MapWindowPoints( tab, NULL, (POINT *)&r, 2 );
        fprintf( f, "%ld,%ld,%ld,%ld\n", r.left + 4, r.top + 3, r.right - 4, r.bottom - 3 );
    }
    fclose( f );
    while (GetMessageW( &msg, NULL, 0, 0 ) > 0) DispatchMessageW( &msg );
    return 0;
}
