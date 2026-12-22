/* consolegpu-probe: does this process have the GPU drivers loaded (libEGL / a Vulkan driver in its Unix maps,
 * read through Z:\proc\self\maps), and what display adapter does it see?
 *   consolegpu-probe.exe show   -- the displays only (GetSystemMetrics, EnumDisplayDevices)
 *   consolegpu-probe.exe kmt    -- the displays, then the D3DKMT adapters (a program that asks about GPUs)
 * Built twice: -mconsole (a console program) and -mwindows (a GUI program). Prints key=value lines. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

typedef LONG NTSTATUS;
typedef struct { UINT hAdapter; LUID AdapterLuid; ULONG NumOfSources; BOOL bPrecisePresentRegionsPreferred; } ADAPTERINFO2;
typedef struct { ULONG NumAdapters; ADAPTERINFO2 *pAdapters; } ENUMADAPTERS2;

static int mapped( const char *what )
{
    HANDLE f = CreateFileA( "Z:\\proc\\self\\maps", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL );
    static char buf[1 << 22];
    DWORD got, total = 0;

    if (f == INVALID_HANDLE_VALUE) return -1;
    while (total < sizeof(buf) - 1 && ReadFile( f, buf + total, sizeof(buf) - 1 - total, &got, NULL ) && got)
        total += got;
    CloseHandle( f );
    buf[total] = 0;
    return strstr( buf, what ) != NULL;
}

int main( int argc, char **argv )
{
    DISPLAY_DEVICEA dd = { sizeof(dd) };
    const char *mode = argc > 1 ? argv[1] : "show";

    printf( "screen=%dx%d\n", GetSystemMetrics( SM_CXSCREEN ), GetSystemMetrics( SM_CYSCREEN ) );
    if (EnumDisplayDevicesA( NULL, 0, &dd, 0 )) printf( "adapter=%s\n", dd.DeviceString );
    else printf( "adapter=(none)\n" );

    if (!strcmp( mode, "kmt" ))
    {
        NTSTATUS (WINAPI *enum2)( ENUMADAPTERS2 * ) =
            (void *)GetProcAddress( GetModuleHandleA( "gdi32.dll" ), "D3DKMTEnumAdapters2" );
        ADAPTERINFO2 info[34];
        ENUMADAPTERS2 desc = { 34, info };
        NTSTATUS status = enum2 ? enum2( &desc ) : -1;

        printf( "kmt=%#lx count=%lu\n", (unsigned long)status, status ? 0ul : desc.NumAdapters );
        memset( &dd, 0, sizeof(dd) );
        dd.cb = sizeof(dd);
        if (EnumDisplayDevicesA( NULL, 0, &dd, 0 )) printf( "adapter-after=%s\n", dd.DeviceString );
    }
    printf( "vulkan=%d\n", mapped( "libvulkan" ) );
    printf( "egl=%d\n", mapped( "libEGL" ) );
    fflush( stdout );
    return 0;
}
