/* deskuistate-probe: WM_CHANGEUISTATE / WM_UPDATEUISTATE sent to the desktop window do not reach every
 * top-level window. A thread of ours owns a top-level window and stops answering; we then send the
 * desktop window (explorer's) WM_CHANGEUISTATE. wine-sg 6541's DefWindowProc handled it on the desktop as
 * on a top-level window: it sent WM_UPDATEUISTATE synchronously to all the desktop's children -- every
 * top-level window of every program -- and explorer (taskbar, Start, desktop) hung on the one that did
 * not answer (apps13 walk 2026-11-30). On Windows the keyboard-cue state belongs to each top-level window. */
#include <windows.h>
#include <stdio.h>

static HANDLE ready, release_evt;
static HWND hung_hwnd;
static volatile LONG hung_got;

static LRESULT CALLBACK hung_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_UPDATEUISTATE) InterlockedIncrement( &hung_got );
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static DWORD WINAPI hung_thread( void *arg )
{
    WNDCLASSW wc = {0};
    MSG msg;
    wc.lpfnWndProc = hung_proc;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.lpszClassName = L"SgHungTop";
    RegisterClassW( &wc );
    hung_hwnd = CreateWindowExW( 0, L"SgHungTop", L"hung", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 10, 10, 200, 100,
                                 NULL, NULL, wc.hInstance, NULL );
    while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    SetEvent( ready );
    WaitForSingleObject( release_evt, INFINITE );   /* not answering: no message loop */
    while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    DestroyWindow( hung_hwnd );
    return 0;
}

int main( void )
{
    HWND desktop = GetDesktopWindow();
    DWORD_PTR res = 0;
    LRESULT r1, r2;
    DWORD t0, el1;
    int fails = 0;

    ready = CreateEventW( NULL, TRUE, FALSE, NULL );
    release_evt = CreateEventW( NULL, TRUE, FALSE, NULL );
    CloseHandle( CreateThread( NULL, 0, hung_thread, NULL, 0, NULL ) );
    WaitForSingleObject( ready, 10000 );
    /* explorer's desktop answers to begin with */
    r1 = SendMessageTimeoutW( desktop, WM_NULL, 0, 0, SMTO_NORMAL, 5000, &res );
    printf( "desktop answers WM_NULL first: %s\n", r1 ? "yes" : "no" );
    if (!r1) fails++;

    t0 = GetTickCount();
    r1 = SendMessageTimeoutW( desktop, WM_CHANGEUISTATE, MAKEWPARAM( UIS_CLEAR, UISF_HIDEACCEL ), 0, SMTO_NORMAL, 4000, &res );
    el1 = GetTickCount() - t0;
    printf( "WM_CHANGEUISTATE to the desktop: %s in %lu ms\n", r1 ? "returned" : "timed out", el1 );
    if (!r1) fails++;
    r1 = SendMessageTimeoutW( desktop, WM_UPDATEUISTATE, MAKEWPARAM( UIS_CLEAR, UISF_HIDEACCEL ), 0, SMTO_NORMAL, 4000, &res );
    printf( "WM_UPDATEUISTATE to the desktop: %s\n", r1 ? "returned" : "timed out" );
    if (!r1) fails++;
    /* and explorer still answers while our window is hung */
    r2 = SendMessageTimeoutW( desktop, WM_NULL, 0, 0, SMTO_NORMAL, 4000, &res );
    printf( "desktop answers WM_NULL after: %s\n", r2 ? "yes" : "no (explorer is hung)" );
    if (!r2) fails++;
    printf( "UPDATEUISTATE reaching the hung window queued: %ld (0 expected before release)\n", hung_got );

    SetEvent( release_evt );
    Sleep( 500 );
    printf( "RESULT: %s\n", fails ? "FAIL" : "PASS" );
    return fails ? 1 : 0;
}
