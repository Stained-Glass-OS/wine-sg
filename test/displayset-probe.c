/* displayset-probe: the displays this process's Wine has, one line (wine-sg 8920 gate)
 *   SCREEN WxH VIRT x,y WxH MONS n MON l,t-r,b WORK l,t-r,b[ P] ...
 * "hold": keeps a window open (the desktop stays, as the lock screen's does while it is up) */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static BOOL CALLBACK mon( HMONITOR m, HDC dc, LPRECT rc, LPARAM lp )
{
    MONITORINFO mi = { sizeof(mi) };
    GetMonitorInfoA( m, &mi );
    printf( " MON %ld,%ld-%ld,%ld WORK %ld,%ld-%ld,%ld%s", mi.rcMonitor.left, mi.rcMonitor.top, mi.rcMonitor.right,
            mi.rcMonitor.bottom, mi.rcWork.left, mi.rcWork.top, mi.rcWork.right, mi.rcWork.bottom,
            (mi.dwFlags & MONITORINFOF_PRIMARY) ? " P" : "" );
    return TRUE;
}

int main( int argc, char **argv )
{
    if (argc > 1 && !strcmp( argv[1], "hold" ))
    {
        MSG msg;
        CreateWindowA( "STATIC", "displayset hold", WS_POPUP | WS_VISIBLE, 0, 0, 50, 50, NULL, NULL, NULL, NULL );
        while (GetMessageA( &msg, NULL, 0, 0 )) DispatchMessageA( &msg );
        return 0;
    }
    printf( "SCREEN %dx%d VIRT %d,%d %dx%d MONS %d", GetSystemMetrics( SM_CXSCREEN ), GetSystemMetrics( SM_CYSCREEN ),
            GetSystemMetrics( SM_XVIRTUALSCREEN ), GetSystemMetrics( SM_YVIRTUALSCREEN ),
            GetSystemMetrics( SM_CXVIRTUALSCREEN ), GetSystemMetrics( SM_CYVIRTUALSCREEN ),
            GetSystemMetrics( SM_CMONITORS ) );
    EnumDisplayMonitors( NULL, NULL, mon, 0 );
    printf( "\n" );
    fflush( stdout );
    return 0;
}
