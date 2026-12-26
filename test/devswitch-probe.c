/* devswitch-probe: twenty-four threads with a window each, and four that make windows and size them all the while (they wait for
 * answers on the same shared X connection), for 13 s, then "alive"; "frozen" when one does not come back. For test/devswitch-gate.sh. */
#include <windows.h>
#include <stdio.h>
static LONG moves;
static LRESULT CALLBACK proc( HWND h, UINT m, WPARAM w, LPARAM l ) { if (m == WM_MOUSEMOVE) InterlockedIncrement( &moves ); return DefWindowProcA( h, m, w, l ); }
static DWORD WINAPI thread( void *arg )
{
    int i = (INT_PTR)arg; MSG m; DWORD t = GetTickCount();
    HWND h = CreateWindowA( "devswitch", "w", WS_POPUP | WS_VISIBLE, 60 + i % 8 * 50, 60 + i / 8 * 40, 48, 38, 0, 0, 0, NULL );
    UpdateWindow( h );
    while (GetTickCount() - t < 13000) { while (PeekMessageA( &m, 0, 0, 0, PM_REMOVE )) DispatchMessageA( &m ); MsgWaitForMultipleObjects( 0, NULL, FALSE, 50, QS_ALLINPUT ); }
    return 0;
}
static LONG made;
static DWORD WINAPI maker( void *arg )
{
    DWORD t = GetTickCount();
    while (GetTickCount() - t < 13000)
    {
        HWND h = CreateWindowA( "devswitch", "m", WS_POPUP | WS_VISIBLE, 500 + (INT_PTR)arg * 40, 400, 30, 30, 0, 0, 0, NULL );
        HDC dc = GetDC( h ); MSG m;
        int i;
        PatBlt( dc, 0, 0, 20, 20, BLACKNESS ); ReleaseDC( h, dc );
        for (i = 1; i < 12; i++) SetWindowPos( h, 0, 0, 0, 30 + i * 3, 30 + i * 2, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE );
        while (PeekMessageA( &m, 0, 0, 0, PM_REMOVE )) DispatchMessageA( &m );
        DestroyWindow( h ); InterlockedIncrement( &made );
    }
    return 0;
}
int main( void )
{
    WNDCLASSA c = { 0 }; HANDLE t[28]; int i;
    c.lpfnWndProc = proc; c.hInstance = GetModuleHandleA( 0 ); c.lpszClassName = "devswitch"; c.hbrBackground = (HBRUSH)6; RegisterClassA( &c );
    for (i = 0; i < 24; i++) t[i] = CreateThread( NULL, 0, thread, (void *)(INT_PTR)i, 0, NULL );
    for (; i < 28; i++) t[i] = CreateThread( NULL, 0, maker, (void *)(INT_PTR)(i - 24), 0, NULL );
    puts( "ready" ); fflush( stdout );
    if (WaitForMultipleObjects( 28, t, TRUE, 25000 )) { printf( "frozen moves=%ld made=%ld\n", moves, made ); fflush( stdout ); TerminateProcess( GetCurrentProcess(), 3 ); }
    printf( "alive moves=%ld made=%ld\n", moves, made );
    return 0;
}
