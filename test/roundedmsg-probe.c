/* roundedmsg-probe.exe: the position messages a window hears while it is made, shown and resized. Built by test/roundedmsg-gate.sh. */
#include <windows.h>
#include <stdio.h>
static int changing, changed, nccalc, before_create, hidden_changed, created;
static LRESULT CALLBACK proc( HWND h, UINT m, WPARAM w, LPARAM l )
{
    if (m == WM_WINDOWPOSCHANGING) changing++;
    if (m == WM_NCCALCSIZE) nccalc++;
    if (m == WM_CREATE) created = 1;
    if (m == WM_WINDOWPOSCHANGED)
    {
        changed++;
        if (!created) before_create++;
        if (!IsWindowVisible( h )) hidden_changed++;   /* Tk: such a window is "withdrawn" */
    }
    return DefWindowProcA( h, m, w, l );
}
static void pump( int ms )
{
    DWORD t = GetTickCount(); MSG m;
    while (GetTickCount() - t < ms) { while (PeekMessageA( &m, 0, 0, 0, PM_REMOVE )) DispatchMessageA( &m ); Sleep( 10 ); }
}
int main( void )
{
    WNDCLASSA c = {0}; HWND h; HRGN rgn = CreateRectRgn( 0, 0, 0, 0 );
    c.lpfnWndProc = proc; c.hInstance = GetModuleHandleA( 0 ); c.lpszClassName = "roundedmsg"; c.hbrBackground = GetStockObject( WHITE_BRUSH );
    RegisterClassA( &c );
    h = CreateWindowA( "roundedmsg", "roundedmsg", WS_OVERLAPPEDWINDOW, 40, 40, 300, 200, 0, 0, 0, 0 );
    printf( "create before=%d changing=%d changed=%d hidden=%d nccalc=%d\n", before_create, changing, changed, hidden_changed, nccalc );
    ShowWindow( h, SW_SHOWNA ); pump( 300 );
    changing = changed = nccalc = 0;
    SetWindowPos( h, 0, 0, 0, 360, 260, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE );
    printf( "resize changing=%d changed=%d nccalc=%d\n", changing, changed, nccalc );
    changing = changed = nccalc = 0;
    SetWindowRgn( h, CreateRectRgn( 0, 0, 200, 200 ), TRUE );
    printf( "ownrgn changing=%d changed=%d rgn=%d\n", changing, changed, GetWindowRgn( h, rgn ) );
    SetWindowRgn( h, 0, TRUE ); pump( 300 );
    printf( "ready\n" ); fflush( stdout ); 
    return 0;
}
