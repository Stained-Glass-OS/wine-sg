/* linkname-probe DIR: the final path of files opened through symbolic links (wine-sg 8979)
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>
static void show( const char *what, const WCHAR *path, DWORD flags )
{
    WCHAR out[1024] = L"?"; struct { FILE_NAME_INFO i; WCHAR more[512]; } n = { 0 }; DWORD len, small;
    HANDLE f = CreateFileW( path, 0, 7, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | flags, NULL );
    if (f == INVALID_HANDLE_VALUE) { printf( "%s=error %lu\n", what, GetLastError() ); return; }
    len = GetFinalPathNameByHandleW( f, out, 1024, 0 ); small = GetFinalPathNameByHandleW( f, NULL, 0, 0 );
    GetFileInformationByHandleEx( f, FileNameInfo, &n, sizeof(n) );
    printf( "%s=%ls\n%s.len=%d\n%s.name=%.*ls\n", what, out, what, len == lstrlenW( out ) && small == len + 1, what, (int)(n.i.FileNameLength / 2), n.i.FileName );
    CloseHandle( f );
}
int wmain( int argc, WCHAR **argv )
{
    WCHAR p[1024]; int i;
    static const struct { const char *what; const WCHAR *path; DWORD flags; } t[] = {
        { "plain", L"real\\file.txt", 0 }, { "case", L"REAL\\File.TXT", 0 }, { "filelink", L"link.txt", 0 }, { "indir", L"dirlink\\file.txt", 0 },
        { "dirlink", L"dirlink", 0 }, { "outside", L"outside\\there.txt", 0 }, { "chain", L"chain", 0 }, { "itself", L"link.txt", FILE_FLAG_OPEN_REPARSE_POINT } };
    for (i = 0; i < 8; i++) { swprintf( p, 1024, L"%ls\\%ls", argv[1], t[i].path ); show( t[i].what, p, t[i].flags ); }
    show( "zone", L"\\\\?\\unix\\etc\\localtime", 0 ); show( "root", L"C:\\", 0 );
    return 0;
}
