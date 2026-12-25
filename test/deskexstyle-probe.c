/* deskexstyle-probe.exe: the desktop and message windows of desktops whose shell has not come yet. For test/deskexstyle-gate.sh. */
#include <windows.h>
#include <stdio.h>
static int bad_top, bad_msg, bad_update, made;
static DWORD WINAPI on_desktop( void *name )
{
    HDESK desk = CreateDesktopA( name, NULL, NULL, 0, GENERIC_ALL, NULL ), old = GetThreadDesktop( GetCurrentThreadId() );
    HWND top, msg, w; RECT r; DWORD ex; POINT pt = { 0, 0 };
    if (!desk || !SetThreadDesktop( desk )) { printf( "desktop %s: error %lu\n", (char *)name, GetLastError() ); return 1; }
    made++;
    top = GetDesktopWindow(); ex = GetWindowLongA( top, GWL_EXSTYLE );
    if (ex) { bad_top++; printf( "desktop window %p: extended style %08lx id %lx\n", top, ex, GetWindowLongA( top, GWL_ID ) ); }
    msg = CreateWindowA( "STATIC", "m", 0, 0, 0, 1, 1, HWND_MESSAGE, 0, 0, NULL );
    if ((ex = GetWindowLongA( GetAncestor( msg, GA_PARENT ), GWL_EXSTYLE ))) { bad_msg++; printf( "message window: extended style %08lx\n", ex ); }
    w = CreateWindowA( "STATIC", "w", WS_POPUP | WS_VISIBLE, 80, 80, 200, 200, 0, 0, 0, NULL );
    ClientToScreen( w, &pt ); InvalidateRect( w, NULL, TRUE );
    if (!GetUpdateRect( w, &r, FALSE ) || r.right - r.left != 200 || pt.x != 80) { bad_update++; printf( "a window at 80,80: at %ld,%ld, update %ld\n", pt.x, pt.y, r.right - r.left ); }
    DestroyWindow( w ); DestroyWindow( msg ); SetThreadDesktop( old ); CloseDesktop( desk );
    return 0;
}
int main(void)
{
    char name[40]; int i, k; HWND used[64]; HANDLE t;
    for (i = 0; i < 12; i++)
    {
        /* windows come and go, as in a session: their places in the shared memory are used again */
        for (k = 0; k < 64; k++) used[k] = CreateWindowExA( WS_EX_LAYOUTRTL | WS_EX_TOOLWINDOW, "STATIC", "u", WS_POPUP, 0, 0, 10, 10, 0, 0, 0, NULL );
        for (k = 0; k < 64; k++) DestroyWindow( used[k] );
        sprintf( name, "sgtest-%d", i ); t = CreateThread( NULL, 0, on_desktop, name, 0, NULL ); WaitForSingleObject( t, 30000 ); CloseHandle( t );
    }
    printf( "desktops=%d top=%d msg=%d update=%d.\n", made, bad_top, bad_msg, bad_update );
    return 0;
}
