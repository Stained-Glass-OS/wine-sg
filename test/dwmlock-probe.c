/* dwmlock-probe.c (wine-sg 8349): a window with the DWM frame extended into its client area (as Discord,
 * Chromium, Paint.NET) painted from one thread while its owner thread moves it. Each move takes the user
 * lock and then the window's surface (update_surface_region); the painting thread's flush held the surface
 * and, drawing the frame (6085), asked the user lock for the window's style: the two threads waited for each
 * other for ever. Prints "moves=N paints=N" and "RESULT: PASS" when both loops finish.
 *   dwmlock-probe.exe [moves] */
#include <windows.h>
#include <dwmapi.h>
#include <stdio.h>
#include <stdlib.h>

static HWND window;
static volatile LONG done, paints;

static LRESULT CALLBACK proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_NCCALCSIZE && wp) return 0;  /* the client area covers the caption */
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static DWORD WINAPI painter( void *arg )
{
    MSG msg;
    while (!done)
    {
        HDC dc = GetDC( window );
        PatBlt( dc, 0, 0, 400, 300, (paints & 1) ? BLACKNESS : WHITENESS );
        ReleaseDC( window, dc );
        PeekMessageW( &msg, 0, 0, 0, PM_REMOVE );  /* flushes the window surfaces */
        InterlockedIncrement( &paints );
    }
    return 0;
}

int main( int argc, char **argv )
{
    WNDCLASSW wc = { 0 };
    MARGINS m = { 0, 0, 32, 0 };
    int i, moves = argc > 1 ? atoi( argv[1] ) : 3000;
    HANDLE thread;
    HRESULT hr;
    MSG msg;

    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.lpszClassName = L"dwmlock";
    RegisterClassW( &wc );
    window = CreateWindowExW( 0, L"dwmlock", L"dwmlock", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                              100, 100, 400, 300, 0, 0, wc.hInstance, 0 );
    hr = DwmExtendFrameIntoClientArea( window, &m );
    printf( "extend=%lx\n", hr );
    fflush( stdout );
    while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    thread = CreateThread( NULL, 0, painter, NULL, 0, NULL );
    for (i = 0; i < moves; i++)
    {
        SetWindowPos( window, 0, 100 + (i & 7), 100 + (i & 3), 400 + (i & 1), 300, SWP_NOZORDER | SWP_NOACTIVATE );
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    }
    done = 1;
    WaitForSingleObject( thread, INFINITE );
    printf( "moves=%d paints=%ld\n", moves, paints );
    printf( "RESULT: %s\n", paints > 0 && hr == S_OK ? "PASS" : "FAIL" );
    DestroyWindow( window );
    return 0;
}
