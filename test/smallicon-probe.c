/* The small icon of a window class registered with only a large one (hIconSm NULL): the icon resource's own
 * 16x16 image, not the 32x32 one shrunk. The resource: 32x32 red, 16x16 blue (and a second icon: 32x32 red,
 * 16x16 green, set later with SetClassLongPtr). */
#include <windows.h>
#include <stdio.h>

static int failures;

static COLORREF middle( HICON icon )
{
    BITMAPINFO info = {{ sizeof(BITMAPINFOHEADER), 16, -16, 1, 32 }};
    HDC dc = CreateCompatibleDC( 0 );
    DWORD *bits, ret;
    HBITMAP bitmap = CreateDIBSection( dc, &info, DIB_RGB_COLORS, (void **)&bits, 0, 0 );

    SelectObject( dc, bitmap );
    DrawIconEx( dc, 0, 0, icon, 16, 16, 0, 0, DI_NORMAL );
    GdiFlush();
    ret = bits[8 * 16 + 8] & 0xffffff;
    DeleteDC( dc );
    DeleteObject( bitmap );
    return ret;
}

static void check( HWND hwnd, DWORD expect, const char *what )
{
    HICON icon = (HICON)GetClassLongPtrW( hwnd, GCLP_HICONSM );
    DWORD got = icon ? middle( icon ) : 0xdeadbeef;

    printf( "%s  %s (%06lx)\n", got == expect ? "PASS" : "FAIL", what, got );
    if (got != expect) failures++;
}

int main(void)
{
    HINSTANCE instance = GetModuleHandleW( NULL );
    HICON first = LoadIconW( instance, MAKEINTRESOURCEW(1) ), second = LoadIconW( instance, MAKEINTRESOURCEW(2) );
    HICON small_icon = LoadImageW( instance, MAKEINTRESOURCEW(2), IMAGE_ICON, 16, 16, 0 );
    WNDCLASSW wc = {0};
    HWND hwnd;

    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = instance;
    wc.lpszClassName = L"smallicon";
    wc.hIcon = first;
    RegisterClassW( &wc );
    hwnd = CreateWindowW( L"smallicon", L"smallicon", WS_OVERLAPPEDWINDOW, 0, 0, 200, 100, 0, 0, instance, NULL );
    check( hwnd, 0x0000ff, "a class with only hIcon: the resource's own small image" );
    SetClassLongPtrW( hwnd, GCLP_HICON, (LONG_PTR)second );
    check( hwnd, 0x00ff00, "... and after SetClassLongPtr(GCLP_HICON)" );
    SetClassLongPtrW( hwnd, GCLP_HICON, (LONG_PTR)first );
    SetClassLongPtrW( hwnd, GCLP_HICONSM, (LONG_PTR)small_icon );
    check( hwnd, 0x00ff00, "a small icon of its own is kept" );
    SetClassLongPtrW( hwnd, GCLP_HICONSM, 0 );
    check( hwnd, 0x0000ff, "... and once taken away, the large one's resource again" );
    printf( "RESULT: %s\n", failures ? "FAIL" : "PASS" );
    return failures != 0;
}
