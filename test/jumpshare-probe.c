/* jumpshare-probe: a program's recent documents as the taskbar reads them, for test/jumpshare-gate.sh.
 *   add ID DOC...     onto the list of ID (SHAddToRecentDocs)
 *   list ID [TIMES]   "ms=N" and the entries' titles, as "ms=N [title][title]"; read so many times (the longest)
 *   open ID N         opens the N-th entry (no program: by its association): "ms=N hr=N", then waits a little
 *   opened FILE       what .sgj documents are opened with here: writes its command line to C:\opened.txt */
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

int wmain( int argc, WCHAR **argv )
{
    HMODULE shell32 = LoadLibraryA( "shell32.dll" );
    HRESULT (WINAPI *load)( const WCHAR *, const WCHAR *, void ** ) = (void *)GetProcAddress( shell32, "SGJumpListLoad" );
    UINT (WINAPI *count)( void * ) = (void *)GetProcAddress( shell32, "SGJumpListCount" );
    BOOL (WINAPI *entry)( void *, UINT, int *, WCHAR *, UINT ) = (void *)GetProcAddress( shell32, "SGJumpListEntry" );
    HRESULT (WINAPI *invoke)( void *, UINT, HWND ) = (void *)GetProcAddress( shell32, "SGJumpListInvoke" );
    void (WINAPI *release)( void * ) = (void *)GetProcAddress( shell32, "SGJumpListFree" );
    void *view = NULL;
    WCHAR title[MAX_PATH];
    int i, kind, n;
    DWORD t;

    CoInitialize( NULL );
    if (argc > 3 && !lstrcmpW( argv[1], L"add" ))
    {
        for (i = 3; i < argc; i++)
        {
            SHARDAPPIDINFOIDLIST info = { NULL, argv[2] };
            if (FAILED(SHParseDisplayName( argv[i], NULL, (ITEMIDLIST **)&info.pidl, 0, NULL ))) { printf( "no %ls\n", argv[i] ); continue; }
            SHAddToRecentDocs( SHARD_APPIDINFOIDLIST, &info );
            Sleep( 50 );
        }
        return 0;
    }
    if (argc > 2 && !lstrcmpW( argv[1], L"opened" ))
    {
        FILE *f = fopen( "C:\\opened.txt", "a" );
        fprintf( f, "%ls\n", argv[2] );
        fclose( f );
        return 0;
    }
    if (argc < 3) return 1;
    t = GetTickCount();
    load( argv[2], NULL, &view );
    n = count( view );
    t = GetTickCount() - t;
    for (i = 1; i < (argc > 3 && argv[1][0] == 'l' ? _wtoi( argv[3] ) : 1); i++)
    {
        DWORD start = GetTickCount();
        release( view );
        load( argv[2], NULL, &view );
        n = count( view );
        t = max( t, GetTickCount() - start );
    }
    if (!lstrcmpW( argv[1], L"list" ))
    {
        printf( "ms=%lu ", t );
        for (i = 0; i < n; i++) if (entry( view, i, &kind, title, MAX_PATH )) printf( kind ? "[%ls]" : "%ls:", title );
        printf( "\n" );
    }
    else
    {
        HRESULT hr;
        t = GetTickCount();
        hr = invoke( view, _wtoi( argv[3] ), NULL );
        printf( "ms=%lu hr=%lx\n", GetTickCount() - t, hr );
        fflush( stdout );
        release( view );
        Sleep( 4000 );
    }
    return 0;
}
