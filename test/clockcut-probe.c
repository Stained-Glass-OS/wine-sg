/* clockcut-probe font: the menu font is "Segoe UI" 9 pt and ClearType is on, kept in the registry
 * clockcut-probe ink: today's short date in that font at the taskbar's size (15 px at 125%), drawn on nothing:
 *   its measured width and how far its ink goes */
#include <windows.h>
#include <stdio.h>
int main( int argc, char **argv )
{
    NONCLIENTMETRICSW n = { sizeof(n) };
    SystemParametersInfoW( SPI_GETNONCLIENTMETRICS, sizeof(n), &n, 0 );
    if (argc > 1 && !strcmp( argv[1], "font" ))
    {
        lstrcpyW( n.lfMenuFont.lfFaceName, L"Segoe UI" );
        SystemParametersInfoW( SPI_SETNONCLIENTMETRICS, sizeof(n), &n, SPIF_UPDATEINIFILE );
        return 0;
    }
    else
    {
        BITMAPINFO bi = { { sizeof(BITMAPINFOHEADER), 300, -40, 1, 32, BI_RGB } };
        HDC dc = CreateCompatibleDC( 0 );
        DWORD *bits;
        HBITMAP b = CreateDIBSection( dc, &bi, DIB_RGB_COLORS, (void **)&bits, NULL, 0 );
        LOGFONTW lf = n.lfMenuFont;
        SYSTEMTIME st;
        WCHAR t[64];
        SIZE s;
        int x, y, l = 300, r = -1;
        lf.lfHeight = -15;
        SelectObject( dc, b );
        SelectObject( dc, CreateFontIndirectW( &lf ) );
        SetBkMode( dc, TRANSPARENT );
        SetTextColor( dc, RGB(255,255,255) );
        GetLocalTime( &st );
        GetDateFormatW( LOCALE_USER_DEFAULT, DATE_SHORTDATE, &st, NULL, t, 64 );
        GetTextExtentPoint32W( dc, t, lstrlenW( t ), &s );
        TextOutW( dc, 20, 5, t, lstrlenW( t ) );
        GdiFlush();
        for (y = 0; y < 40; y++) for (x = 0; x < 300; x++) if (bits[y * 300 + x] & 0xf0f0f0) { if (x < l) l = x; if (x > r) r = x; }
        printf( "%ls font=%ld measured=%ld ink=%d\n", t, n.lfMenuFont.lfHeight, s.cx, r - l + 1 );
    }
    return 0;
}
