/* fgsetfocus-probe.exe [DELAY]: a program whose window is shown while the person works in another one, and which then
 * calls SetFocus for its edit box. Says what it has; until its window is closed or "stop" is typed at it. For test/fgsetfocus-gate.sh. */
#include <windows.h>
#include <stdio.h>
static HWND ed;
static LRESULT CALLBACK proc( HWND h, UINT m, WPARAM w, LPARAM l )
{
    if (m == WM_SETFOCUS && ed) SetFocus( ed );
    if (m == WM_DESTROY) PostQuitMessage( 0 );
    return DefWindowProcA( h, m, w, l );
}
static void state( HWND h, const char *n )
{
    char t[100]; HWND f = GetFocus();
    GetWindowTextA( ed, t, sizeof(t) );
    printf( "%s active=%s focus=%s foreground=%s text=%s.\n", n, GetActiveWindow() == h ? "me" : GetActiveWindow() ? "other" : "none",
            f == h ? "me" : f == ed ? "child" : f ? "other" : "none", GetForegroundWindow() == h ? "me" : "other", t );
    fflush( stdout );
}
static void pump( DWORD ms )
{
    MSG m; DWORD t = GetTickCount();
    while (GetTickCount() - t < ms) { while (PeekMessageA( &m, 0, 0, 0, PM_REMOVE )) { TranslateMessage( &m ); DispatchMessageA( &m ); } Sleep( 5 ); }
}
int main( int argc, char **argv )
{
    WNDCLASSA c = { 0 }; HWND h, prev; int i;
    Sleep( argc > 1 ? atoi( argv[1] ) : 0 );
    c.lpfnWndProc = proc; c.hInstance = GetModuleHandleA( 0 ); c.lpszClassName = "fgsetfocus"; c.hbrBackground = (HBRUSH)6; RegisterClassA( &c );
    h = CreateWindowA( "fgsetfocus", "FgSetFocus", WS_OVERLAPPEDWINDOW, 640, 420, 500, 300, 0, 0, 0, 0 );
    ed = CreateWindowA( "EDIT", "", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 10, 10, 300, 24, h, 0, 0, 0 );
    ShowWindow( h, SW_SHOW ); pump( 500 ); state( h, "shown" );
    prev = SetFocus( ed ); state( h, "setfocus" ); printf( "returned %d\n", prev != 0 );
    pump( 500 ); state( h, "later" );
    for (i = 0; i < 30; i++) { SetFocus( h ); SetFocus( ed ); pump( 100 ); }   /* it goes on asking while the person types */
    state( h, "typed" ); puts( "ready" ); fflush( stdout );
    pump( 6000 ); state( h, "end" );
    return 0;
}
