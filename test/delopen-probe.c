/* delopen-probe: DeleteFile on a file a program has mapped, or only has open (wine-sg 8975, ledger i1849)
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>
#include <string.h>

#define SHARE (FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE)
static int fails;
static char dir[MAX_PATH], buf[64];
static void check( int ok, const char *what )
{
    printf( "%s  %s (error %lu)\n", ok ? "PASS" : "FAIL", what, GetLastError() );
    if (!ok) fails++;
}
static const char *path( const char *name ) { static char p[4][MAX_PATH]; static int i; i = (i + 1) % 4; snprintf( p[i], MAX_PATH, "%s\\%s", dir, name ); return p[i]; }
static int put( const char *p, const char *text )
{
    DWORD n; HANDLE f = CreateFileA( p, GENERIC_WRITE, SHARE, NULL, CREATE_ALWAYS, 0, NULL );
    if (f == INVALID_HANDLE_VALUE) return 0;
    WriteFile( f, text, strlen( text ), &n, NULL ); CloseHandle( f ); return n == strlen( text );
}
static const char *get( HANDLE f ) { DWORD n = 0; SetFilePointer( f, 0, NULL, FILE_BEGIN ); ReadFile( f, buf, sizeof(buf) - 1, &n, NULL ); buf[n] = 0; return buf; }
static const char *read_file( const char *p )
{
    HANDLE f = CreateFileA( p, GENERIC_READ, SHARE, NULL, OPEN_EXISTING, 0, NULL );
    if (f == INVALID_HANDLE_VALUE) return "(none)";
    get( f ); CloseHandle( f ); return buf;
}
static int gone( const char *p ) { return GetFileAttributesA( p ) == INVALID_FILE_ATTRIBUTES && GetLastError() == ERROR_FILE_NOT_FOUND; }
static BOOL del( const char *p ) { SetLastError( 0 ); return DeleteFileA( p ); }

int main( int argc, char **argv )
{
    HANDLE f, m; char *view; const char *p, *q; BOOL ret; DWORD attr; char self[MAX_PATH];

    strcpy( dir, argv[1] ); CreateDirectoryA( dir, NULL );
    if (argc > 2 && !strcmp( argv[2], "socket" ))   /* the gate made DIR\sock */
    {
        ret = del( path( "sock" ) ); check( ret, "an AF_UNIX socket's file is deleted" );
        return fails;
    }

    /* an installer over an open program: its file mapped for data, the handle closed (Firefox's omni.ja) */
    p = path( "omni.ja" ); put( p, "old" );
    f = CreateFileA( p, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL );
    m = CreateFileMappingA( f, NULL, PAGE_READONLY, 0, 0, NULL ); view = MapViewOfFile( m, FILE_MAP_READ, 0, 0, 0 ); CloseHandle( f );
    ret = del( p ); check( !ret && GetLastError() == ERROR_ACCESS_DENIED, "a mapped file cannot be deleted" );
    check( GetFileAttributesA( p ) != INVALID_FILE_ATTRIBUTES, "and is still there" );
    CloseHandle( m );
    ret = del( p ); check( !ret && GetLastError() == ERROR_ACCESS_DENIED, "nor with only the view left" );
    q = path( "moved.tmp" );
    check( MoveFileA( p, q ), "it can be moved out of the way" );
    check( put( p, "new" ), "and a new one put in its place" );
    check( !memcmp( view, "old", 3 ), "the program still sees the old one" );
    UnmapViewOfFile( view );
    check( !strcmp( read_file( p ), "new" ), "the new one is there after the program let go" );
    check( del( q ) && gone( q ), "and the old one can be deleted then" );
    del( p );

    /* only open */
    p = path( "open.txt" ); put( p, "old" );
    f = CreateFileA( p, GENERIC_READ, SHARE, NULL, OPEN_EXISTING, 0, NULL );
    check( del( p ), "a file that is open, and shared for deletion, is deleted" );
    check( gone( p ), "its name is gone at once" );
    check( !strcmp( get( f ), "old" ), "who has it open still reads it" );
    check( put( p, "new" ), "a new file takes the name" );
    CloseHandle( f );
    check( !strcmp( read_file( p ), "new" ), "and is there after the old one is closed" );
    del( p );
    p = path( "sub" ); CreateDirectoryA( p, NULL ); q = path( "sub\\x" ); put( q, "x" );
    f = CreateFileA( q, GENERIC_READ, SHARE, NULL, OPEN_EXISTING, 0, NULL );
    del( q ); check( RemoveDirectoryA( p ), "a folder whose last file is deleted but open can be removed" ); CloseHandle( f );

    /* as before */
    p = path( "excl" ); put( p, "x" );
    f = CreateFileA( p, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL );
    ret = del( p ); check( !ret && GetLastError() == ERROR_SHARING_VIOLATION, "not shared for deletion: a sharing violation" );
    CloseHandle( f ); check( del( p ) && gone( p ), "deleted once closed" );
    p = path( "ro" ); put( p, "x" ); SetFileAttributesA( p, FILE_ATTRIBUTE_READONLY );
    ret = del( p ); check( !ret && GetLastError() == ERROR_ACCESS_DENIED, "a read-only file: access denied" );
    SetFileAttributesA( p, FILE_ATTRIBUTE_NORMAL ); check( del( p ), "and deleted once it is not" );
    GetModuleFileNameA( NULL, self, sizeof(self) ); p = path( "image.exe" ); CopyFileA( self, p, FALSE );
    f = CreateFileA( p, GENERIC_READ, SHARE, NULL, OPEN_EXISTING, 0, NULL );
    m = CreateFileMappingA( f, NULL, PAGE_READONLY | SEC_IMAGE, 0, 0, NULL );
    ret = del( p ); check( m && !ret && GetLastError() == ERROR_ACCESS_DENIED, "a program's image: access denied" );
    CloseHandle( m ); CloseHandle( f ); check( del( p ), "and deleted once it is not in use" );
    p = path( "adir" ); CreateDirectoryA( p, NULL );
    ret = del( p ); check( !ret && GetLastError() == ERROR_ACCESS_DENIED, "a folder is not a file: access denied" ); RemoveDirectoryA( p );
    ret = del( path( "none" ) ); check( !ret && GetLastError() == ERROR_FILE_NOT_FOUND, "no such file" );
    ret = del( "nul" ); attr = GetLastError(); check( !ret && attr == ERROR_INVALID_PARAMETER, "nul is not deleted" );
    printf( "done %d\n", fails );
    return fails;
}
