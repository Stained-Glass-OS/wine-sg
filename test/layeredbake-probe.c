/* layeredbake-probe: an owned WS_EX_LAYERED tool window with SetLayeredWindowAttributes
 * (colour key RGB(254,254,254) + alpha 128, as WinForms' Opacity + TransparencyKey make for
 * ObjectListView's GlassPanelForm), painted all key colour with a red 40x40 square at 20,20.
 * Prints the panel's X window id (its "__wine_x11_whole_window" property) and stays 20 s. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

static LRESULT CALLBACK wndproc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_PAINT)
    {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint( hwnd, &ps );
        HBRUSH brush;
        RECT rc;

        GetClientRect( hwnd, &rc );
        brush = CreateSolidBrush( RGB(254, 254, 254) );
        FillRect( dc, &rc, brush );
        DeleteObject( brush );
        SetRect( &rc, 20, 20, 60, 60 );
        brush = CreateSolidBrush( RGB(255, 0, 0) );
        FillRect( dc, &rc, brush );
        DeleteObject( brush );
        EndPaint( hwnd, &ps );
        return 0;
    }
    if (msg == WM_ERASEBKGND) return 1;
    return DefWindowProcW( hwnd, msg, wp, lp );
}

int main( void )
{
    WNDCLASSW wc = {0};
    HWND owner, panel;
    DWORD start = GetTickCount();
    MSG msg;

    wc.lpfnWndProc = wndproc;
    wc.hInstance = GetModuleHandleW( NULL );
    wc.lpszClassName = L"layeredbake";
    RegisterClassW( &wc );
    owner = CreateWindowExW( 0, L"STATIC", L"layeredbake owner", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                             50, 50, 400, 300, 0, 0, 0, 0 );
    panel = CreateWindowExW( WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW, L"layeredbake",
                             L"layeredbake panel", WS_POPUP, 100, 100, 200, 150, owner, 0, 0, 0 );
    SetLayeredWindowAttributes( panel, RGB(254, 254, 254), 128, LWA_COLORKEY | LWA_ALPHA );
    ShowWindow( panel, SW_SHOWNOACTIVATE );
    UpdateWindow( panel );
    while (GetTickCount() - start < 3000)
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    printf( "panel 0x%lx\n", (unsigned long)(ULONG_PTR)GetPropA( panel, "__wine_x11_whole_window" ) );
    fflush( stdout );
    while (GetTickCount() - start < 20000)
    {
        MsgWaitForMultipleObjects( 0, NULL, FALSE, 100, QS_ALLINPUT );
        while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    }
    return 0;
}
