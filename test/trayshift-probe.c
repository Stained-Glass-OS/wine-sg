/* trayshift-probe: when one notification-area icon goes, the others move
 * along the bar and must still show their pictures (GitHub #38: ending
 * Discord from Task Manager left every other program's tray icon blank,
 * still there for the pointer). A yellow icon comes first, then red, green
 * and blue ones; the yellow one goes (mode "kill": its process is ended,
 * as Task Manager's End task does; mode "delete": NIM_DELETE), and each
 * remaining icon's place on the screen is read back. Prints name=value lines.
 *   trayshift-probe.exe kill|delete      (the child: trayshift-probe.exe child)
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <string.h>

static HICON make_icon( DWORD argb )
{
    BITMAPINFO bi = {{ sizeof(BITMAPINFOHEADER), 16, -16, 1, 32, BI_RGB }};
    DWORD *px;
    HDC dc = CreateCompatibleDC( NULL );
    HBITMAP color = CreateDIBSection( dc, &bi, DIB_RGB_COLORS, (void **)&px, NULL, 0 ), mask = CreateBitmap( 16, 16, 1, 1, NULL );
    ICONINFO ii = { TRUE, 0, 0, mask, color };
    HICON icon;
    int i;
    for (i = 0; i < 256; i++) px[i] = argb;
    icon = CreateIconIndirect( &ii );
    DeleteObject( color ); DeleteObject( mask ); DeleteDC( dc );
    return icon;
}

static void pump( DWORD ms )
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
        Sleep( 20 );
    }
}

static BOOL add_icon( HWND owner, UINT id, DWORD argb, const WCHAR *tip )
{
    NOTIFYICONDATAW nid = { sizeof(nid) };
    nid.hWnd = owner; nid.uID = id; nid.uFlags = NIF_ICON | NIF_TIP;
    nid.hIcon = make_icon( argb );
    lstrcpynW( nid.szTip, tip, ARRAYSIZE(nid.szTip) );
    return Shell_NotifyIconW( NIM_ADD, &nid );
}

/* where an icon is now: its rectangle on the screen, as the shell says */
static BOOL icon_rect( HWND owner, UINT id, RECT *r )
{
    NOTIFYICONIDENTIFIER nii = { sizeof(nii) };
    nii.hWnd = owner; nii.uID = id;
    return Shell_NotifyIconGetRect( &nii, r ) == S_OK;
}

/* how many of the rectangle's pixels are the colour (R,G,B) */
static int count_colour( const RECT *r, int R, int G, int B )
{
    HDC dc = GetDC( NULL );
    int x, y, n = 0;
    for (y = r->top; y < r->bottom; y++)
        for (x = r->left; x < r->right; x++)
        {
            COLORREF c = GetPixel( dc, x, y );
            if (abs( GetRValue( c ) - R ) < 40 && abs( GetGValue( c ) - G ) < 40 && abs( GetBValue( c ) - B ) < 40) n++;
        }
    ReleaseDC( NULL, dc );
    return n;
}

int main( int argc, char **argv )
{
    static const struct { DWORD argb; int r, g, b; const WCHAR *tip; } cols[3] =
    {
        { 0xFFFF0000, 255, 0, 0, L"red" }, { 0xFF00FF00, 0, 255, 0, L"green" }, { 0xFF0000FF, 0, 0, 255, L"blue" },
    };
    HWND owners[3], first = NULL;
    PROCESS_INFORMATION pi = { 0 };
    const char *mode = argc > 1 ? argv[1] : "kill";
    int i;

    if (!strcmp( mode, "child" ))
    {
        HWND w = CreateWindowW( L"STATIC", L"trayshift child", 0, 0, 0, 0, 0, NULL, NULL, NULL, NULL );
        add_icon( w, 1, 0xFFFFFF00, L"yellow" );
        for (;;) pump( 1000 );
    }

    if (!strcmp( mode, "kill" ))
    {
        STARTUPINFOA si = { sizeof(si) };
        char cmd[MAX_PATH + 16];
        GetModuleFileNameA( NULL, cmd, MAX_PATH );
        strcat( cmd, " child" );
        if (!CreateProcessA( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi )) { printf( "child=0\n" ); return 1; }
        pump( 2500 );
    }
    else
    {
        first = CreateWindowW( L"STATIC", L"trayshift first", 0, 0, 0, 0, 0, NULL, NULL, NULL, NULL );
        add_icon( first, 1, 0xFFFFFF00, L"yellow" );
        pump( 500 );
    }
    for (i = 0; i < 3; i++)
    {
        owners[i] = CreateWindowW( L"STATIC", cols[i].tip, 0, 0, 0, 0, 0, NULL, NULL, NULL, NULL );
        printf( "add_%ls=%d\n", cols[i].tip, add_icon( owners[i], 1, cols[i].argb, cols[i].tip ) );
        pump( 400 );
    }
    pump( 1500 );
    for (i = 0; i < 3; i++)
    {
        RECT r;
        if (!icon_rect( owners[i], 1, &r )) { printf( "before_%ls=norect\n", cols[i].tip ); continue; }
        printf( "before_%ls=%d at %ld,%ld\n", cols[i].tip, count_colour( &r, cols[i].r, cols[i].g, cols[i].b ), r.left, r.top );
    }

    if (pi.hProcess)
    {
        TerminateProcess( pi.hProcess, 1 );
        WaitForSingleObject( pi.hProcess, 5000 );
    }
    else
    {
        NOTIFYICONDATAW nid = { sizeof(nid) };
        nid.hWnd = first; nid.uID = 1;
        Shell_NotifyIconW( NIM_DELETE, &nid );
    }
    pump( 2500 );

    for (i = 0; i < 3; i++)
    {
        RECT r;
        if (!icon_rect( owners[i], 1, &r )) { printf( "after_%ls=norect\n", cols[i].tip ); continue; }
        printf( "after_%ls=%d at %ld,%ld\n", cols[i].tip, count_colour( &r, cols[i].r, cols[i].g, cols[i].b ), r.left, r.top );
    }
    for (i = 0; i < 3; i++)
    {
        NOTIFYICONDATAW nid = { sizeof(nid) };
        nid.hWnd = owners[i]; nid.uID = 1;
        Shell_NotifyIconW( NIM_DELETE, &nid );
    }
    return 0;
}
