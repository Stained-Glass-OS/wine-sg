/* feshare-probe, for test/feshare-gate.sh:
 *   recent FILE...      opened lately, the last one last (SHAddToRecentDocs)
 *   frequent FOLDER...  visited often, the first most (File Explorer's own count)
 *   same FILE           "capitals=N folder=N": whether the items SHSimpleIDListFromPath makes (a change notice by path has
 *                       them) match the real ones: the folder of the file by its short path; the file by its path in capitals
 *   window              "ms=N": how long File Explorer's window took to answer; nothing when there is none */
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

int wmain( int argc, WCHAR **argv )
{
    int i;

    CoInitialize( NULL );
    if (!lstrcmpW( argv[1], L"recent" ))
        for (i = 2; i < argc; i++) { SHAddToRecentDocs( SHARD_PATHW, argv[i] ); Sleep( 1100 ); }
    else if (!lstrcmpW( argv[1], L"frequent" ))
        for (i = 2; i < argc; i++)
        {
            struct { DWORD count; FILETIME last; } data = { 100 - i };
            GetSystemTimeAsFileTime( &data.last );
            RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Stained Glass\\Explorer\\QuickAccess\\Frequent", argv[i], REG_BINARY, &data, sizeof(data) );
        }
    else if (!lstrcmpW( argv[1], L"same" ))
    {
        ITEMIDLIST *(WINAPI *simple)( const void * ) = (void *)GetProcAddress( GetModuleHandleA( "shell32.dll" ), (char *)162 );
        ITEMIDLIST *real = ILCreateFromPathW( argv[2] ), *one, *two;
        WCHAR path[MAX_PATH];
        GetShortPathNameW( argv[2], path, MAX_PATH );
        one = simple( path );
        lstrcpyW( path, argv[2] ); CharUpperW( path );
        two = simple( path );
        printf( "capitals=%d ", two && ILIsEqual( real, two ) );
        ILRemoveLastID( one ); ILRemoveLastID( real );
        printf( "folder=%d\n", ILIsEqual( one, real ) );
    }
    else
    {
        HWND w = FindWindowW( L"ExplorerWClass", NULL );
        DWORD t = GetTickCount();
        DWORD_PTR res;
        if (!w || !IsWindowVisible( w )) return 1;
        if (SendMessageTimeoutW( w, WM_NULL, 0, 0, SMTO_NORMAL, 20000, &res )) printf( "ms=%lu\n", GetTickCount() - t );
        else puts( "dead" );
    }
    return 0;
}
