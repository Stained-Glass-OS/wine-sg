/* devswitch-probe: twenty-four threads with a window each, for 13 s, then "alive". For test/devswitch-gate.sh. */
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
int main( void )
{
    WNDCLASSA c = { 0 }; HANDLE t[24]; int i;
    c.lpfnWndProc = proc; c.hInstance = GetModuleHandleA( 0 ); c.lpszClassName = "devswitch"; c.hbrBackground = (HBRUSH)6; RegisterClassA( &c );
    for (i = 0; i < 24; i++) t[i] = CreateThread( NULL, 0, thread, (void *)(INT_PTR)i, 0, NULL );
    puts( "ready" ); fflush( stdout );
    WaitForMultipleObjects( 24, t, TRUE, 45000 );
    printf( "alive moves=%ld\n", moves );
    return 0;
}
