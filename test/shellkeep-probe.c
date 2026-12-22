/* shellkeep-probe GOFILE: a program with a window while the shell ends and starts again
 * (wine-sg 8884). Shows a red window titled "sgkeep-probe", prints UP; then -- without
 * reading its messages, so it has not heard yet that its X window is gone -- waits for
 * GOFILE, hides and shows its window (prints TOUCHED), and keeps running. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static HWND probe_hwnd;
static int button_seen = -1;

/* its taskbar button: a visible child of the taskbar whose id is this window */
static BOOL CALLBACK find_button( HWND child, LPARAM lp )
{
    if ((HWND)(LONG_PTR)GetDlgCtrlID( child ) == probe_hwnd && IsWindowVisible( child )) { *(int *)lp = 1; return FALSE; }
    return TRUE;
}

static void say_button(void)
{
    HWND tray = FindWindowW( L"Shell_TrayWnd", NULL );
    int there = 0;
    if (tray) EnumChildWindows( tray, find_button, (LPARAM)&there );
    if (there != button_seen) { printf( "BUTTON %d\n", there ); fflush( stdout ); button_seen = there; }
}

static LRESULT CALLBACK proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_TIMER && wp == 2) { say_button(); return 0; }
    if (msg == WM_TIMER)
    {
        RECT r;
        GetClientRect( hwnd, &r );
        printf( "TICK visible %d iconic %d client %ld,%ld style %08lx upd %d\n", IsWindowVisible( hwnd ), IsIconic( hwnd ),
                r.right, r.bottom, GetWindowLongW( hwnd, GWL_STYLE ), GetUpdateRect( hwnd, NULL, FALSE ) );
        fflush( stdout );
        if (strcmp( getenv( "SG_PROBE_TICK" ), "report" )) InvalidateRect( hwnd, NULL, TRUE );
        return 0;
    }
    if (msg == WM_PAINT)
    {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint( hwnd, &ps );
        HBRUSH red = CreateSolidBrush( RGB(255, 0, 0) );
        FillRect( dc, &ps.rcPaint, red );
        DeleteObject( red );
        EndPaint( hwnd, &ps );
        if (getenv( "SG_PROBE_SAY_PAINT" )) { printf( "PAINT %ld,%ld-%ld,%ld\n", ps.rcPaint.left, ps.rcPaint.top, ps.rcPaint.right, ps.rcPaint.bottom ); fflush( stdout ); }
        return 0;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

int main( int argc, char **argv )
{
    WNDCLASSW wc = { 0 };
    HWND hwnd;
    MSG msg;
    int i;

    if (argc < 2) return 2;
    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.lpszClassName = L"SgKeepProbe";
    wc.hCursor = LoadCursorW( NULL, (LPCWSTR)IDC_ARROW );
    RegisterClassW( &wc );
    hwnd = CreateWindowW( L"SgKeepProbe", L"sgkeep-probe", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                          200, 150, 320, 240, NULL, NULL, wc.hInstance, NULL );
    UpdateWindow( hwnd );
    probe_hwnd = hwnd;
    SetTimer( hwnd, 2, 300, NULL );
    for (i = 0; i < 20; i++)
    {
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        Sleep( 100 );
    }
    printf( "UP\n" );
    fflush( stdout );
    for (i = 0; i < 600 && GetFileAttributesA( argv[1] ) == INVALID_FILE_ATTRIBUTES; i++) Sleep( 100 );
    ShowWindow( hwnd, SW_HIDE );
    ShowWindow( hwnd, SW_SHOW );
    UpdateWindow( hwnd );
    printf( "TOUCHED\n" );
    fflush( stdout );
    if (getenv( "SG_PROBE_TICK" )) SetTimer( hwnd, 1, 1000, NULL );
    while (GetMessageW( &msg, NULL, 0, 0 )) DispatchMessageW( &msg );
    return 0;
}
