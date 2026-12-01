/* newfont-probe: is a font family known to DirectWrite's system collection and to GDI?
 * (test/newfont-gate.sh, patches/sg/8621)
 *   newfont-probe.exe FAMILY -> "DWRITE <0/1>" and "GDI <0/1>" */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <dwrite.h>
#include <stdio.h>

static int CALLBACK enum_proc( const LOGFONTW *lf, const TEXTMETRICW *tm, DWORD type, LPARAM lp )
{
    *(int *)lp = 1;
    return 0;
}

int wmain( int argc, WCHAR **argv )
{
    IDWriteFactory *factory;
    IDWriteFontCollection *coll;
    UINT32 index = 0;
    BOOL exists = FALSE;
    LOGFONTW lf = { 0 };
    int gdi = 0;
    HDC hdc;

    if (argc < 2) return 2;
    if (SUCCEEDED( DWriteCreateFactory( DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory, (IUnknown **)&factory ) ) &&
        SUCCEEDED( IDWriteFactory_GetSystemFontCollection( factory, &coll, FALSE ) ))
        IDWriteFontCollection_FindFamilyName( coll, argv[1], &index, &exists );
    printf( "DWRITE %d\n", exists ? 1 : 0 );
    hdc = GetDC( 0 );
    lf.lfCharSet = DEFAULT_CHARSET;
    lstrcpynW( lf.lfFaceName, argv[1], LF_FACESIZE );
    EnumFontFamiliesExW( hdc, &lf, enum_proc, (LPARAM)&gdi, 0 );
    printf( "GDI %d\n", gdi );
    return 0;
}
