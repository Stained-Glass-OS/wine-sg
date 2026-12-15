/* DwmExtendFrameIntoClientArea "sheet of glass" (patches/sg/0435), for
 * test/glass-gate.sh: a popup drawn with a 32-bit DIB whose left half is
 * transparent and right half opaque blue.
 *   glass-probe DIR  -- prints "GLASS <xid>" after negative margins, waits
 *                       for DIR\next, prints "OPAQUE <xid>" after zero margins,
 *                       waits for DIR\done
 *   glass-probe DIR blur -- the same with DwmEnableBlurBehindWindow on (an empty
 *                       blur region, as GTK 4 asks for its client-side shadows)
 *                       and off (8363)
 *   glass-probe DIR blurmargins -- blur behind on, then zero margins (WezTerm):
 *                       prints "STILL <hr> <xid> <n>" -- n is the number of
 *                       WM_WINDOWPOSCHANGED sent during that call -- waits
 *                       for DIR\still, then turns blur behind off (8380)
 *   glass-probe DIR framed -- blur behind on a captioned, framed window (GTK 3's
 *                       windows): prints "FRAME dx dy", the client area's place in
 *                       the window, after "GLASS"; its frame and caption stay
 *                       opaque (8808)
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <dwmapi.h>
#include <stdio.h>
#include <string.h>

#define W 200
#define H 100

static int poschanged;

static LRESULT CALLBACK wndproc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_WINDOWPOSCHANGED) poschanged++;
    if (msg == WM_PAINT)
    {
        static DWORD bits[W * H];
        BITMAPINFO bmi = {{ sizeof(BITMAPINFOHEADER), W, -H, 1, 32, BI_RGB }};
        PAINTSTRUCT ps;
        HDC hdc = BeginPaint( hwnd, &ps ), mem = CreateCompatibleDC( hdc );
        void *dib;
        HBITMAP bmp = CreateDIBSection( hdc, &bmi, DIB_RGB_COLORS, &dib, NULL, 0 ), old;
        int x, y;
        for (y = 0; y < H; y++) for (x = 0; x < W; x++) bits[y * W + x] = x < W / 2 ? 0 : 0xff0000ff;
        memcpy( dib, bits, sizeof(bits) );
        old = SelectObject( mem, bmp );
        BitBlt( hdc, 0, 0, W, H, mem, 0, 0, SRCCOPY );
        SelectObject( mem, old );
        DeleteObject( bmp );
        DeleteDC( mem );
        EndPaint( hwnd, &ps );
        return 0;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static void pump( DWORD ms )
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) { TranslateMessage( &msg ); DispatchMessageW( &msg ); }
        Sleep( 10 );
    }
}

static void wait_for( const char *dir, const char *name )
{
    char path[MAX_PATH];
    int i;
    snprintf( path, sizeof(path), "%s\\%s", dir, name );
    for (i = 0; i < 600 && GetFileAttributesA( path ) == INVALID_FILE_ATTRIBUTES; i++) pump( 100 );
}

int main( int argc, char **argv )
{
    WNDCLASSW wc = { 0, wndproc, 0, 0, GetModuleHandleW( NULL ), 0, 0, 0, 0, L"glassprobe" };
    MARGINS glass = { -1, -1, -1, -1 }, none = { 0, 0, 0, 0 };
    HWND hwnd;
    HRESULT hr;

    if (argc < 2) return 2;
    RegisterClassW( &wc );
    if (argc > 2 && !strcmp( argv[2], "framed" ))
    {
        RECT rc = { 0, 0, W, H };
        AdjustWindowRect( &rc, WS_OVERLAPPEDWINDOW, FALSE );
        hwnd = CreateWindowExW( 0, L"glassprobe", L"glass framed", WS_OVERLAPPEDWINDOW,
                                100, 100, rc.right - rc.left, rc.bottom - rc.top, NULL, NULL, NULL, NULL );
    }
    else
        hwnd = CreateWindowExW( WS_EX_TOOLWINDOW | WS_EX_TOPMOST, L"glassprobe", L"glass", WS_POPUP,
                                100, 100, W, H, NULL, NULL, NULL, NULL );
    ShowWindow( hwnd, SW_SHOWNA );
    UpdateWindow( hwnd );
    pump( 300 );

    hr = DwmExtendFrameIntoClientArea( NULL, NULL );
    printf( "NULLMARGINS %08lx\n", hr );
    if (argc > 2 && (!strncmp( argv[2], "blur", 4 ) || !strcmp( argv[2], "framed" )))
    {
        DWM_BLURBEHIND bb = { DWM_BB_ENABLE | DWM_BB_BLURREGION, TRUE, CreateRectRgn( 0, 0, -1, -1 ), FALSE };
        hr = DwmEnableBlurBehindWindow( hwnd, &bb );
    }
    else hr = DwmExtendFrameIntoClientArea( hwnd, &glass );
    pump( 1000 );
    printf( "GLASS %08lx %lx\n", hr, (ULONG)(ULONG_PTR)GetPropA( hwnd, "__wine_x11_whole_window" ) );
    if (argc > 2 && !strcmp( argv[2], "framed" ))
    {
        RECT wr;
        POINT pt = { 0, 0 };
        GetWindowRect( hwnd, &wr );
        ClientToScreen( hwnd, &pt );
        printf( "FRAME %ld %ld\n", pt.x - wr.left, pt.y - wr.top );
    }
    fflush( stdout );
    wait_for( argv[1], "next" );

    if (argc > 2 && !strcmp( argv[2], "blurmargins" ))
    {
        /* zero margins do not take blur behind's glass away, and say so
         * without resizing the frame under the caller (WezTerm holds its
         * window state across the call and panicked on the nested message) */
        int before = poschanged;
        hr = DwmExtendFrameIntoClientArea( hwnd, &none );
        printf( "STILL %08lx %lx %d\n", hr, (ULONG)(ULONG_PTR)GetPropA( hwnd, "__wine_x11_whole_window" ),
                poschanged - before );
        fflush( stdout );
        pump( 1000 );
        wait_for( argv[1], "still" );
    }
    if (argc > 2 && (!strncmp( argv[2], "blur", 4 ) || !strcmp( argv[2], "framed" )))
    {
        DWM_BLURBEHIND bb = { DWM_BB_ENABLE, FALSE, NULL, FALSE };
        hr = DwmEnableBlurBehindWindow( hwnd, &bb );
    }
    else hr = DwmExtendFrameIntoClientArea( hwnd, &none );
    pump( 1000 );
    printf( "OPAQUE %08lx %lx\n", hr, (ULONG)(ULONG_PTR)GetPropA( hwnd, "__wine_x11_whole_window" ) );
    fflush( stdout );
    wait_for( argv[1], "done" );
    DestroyWindow( hwnd );
    return 0;
}
