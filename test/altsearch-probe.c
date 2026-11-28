/* test/altsearch-gate.sh's probe (8553): LoadLibraryEx with LOAD_WITH_ALTERED_SEARCH_PATH and a bare DLL
 * name in a process that set default DLL directories (SetDefaultDllDirectories), as JNA loads "shell32"
 * in JetBrains Toolbox.
 *   Before=<0|1> <error>   bare name, altered search path, no default directories
 *   Bare=<0|1> <error>     the same after SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_DEFAULT_DIRS)
 *   Full=<0|1> <error>     a fully qualified name, altered search path, default directories
 *   Both=<0|1> <error>     altered search path together with a LOAD_LIBRARY_SEARCH flag (refused on Windows)
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>

static void try( const char *tag, const WCHAR *name, DWORD flags )
{
    HMODULE mod;
    SetLastError( 0xdeadbeef );
    mod = LoadLibraryExW( name, NULL, flags );
    printf( "%s=%d %lu\n", tag, mod != NULL, mod ? 0 : GetLastError() );
    if (mod) FreeLibrary( mod );
}

int main( void )
{
    WCHAR full[MAX_PATH];

    setvbuf( stdout, NULL, _IONBF, 0 );
    GetSystemDirectoryW( full, MAX_PATH - 20 );
    lstrcatW( full, L"\\shlwapi.dll" );
    try( "Before", L"version", LOAD_WITH_ALTERED_SEARCH_PATH );
    if (!SetDefaultDllDirectories( LOAD_LIBRARY_SEARCH_DEFAULT_DIRS )) { printf( "SetDefault failed %lu\n", GetLastError() ); return 1; }
    try( "Bare", L"shell32", LOAD_WITH_ALTERED_SEARCH_PATH );
    try( "Full", full, LOAD_WITH_ALTERED_SEARCH_PATH );
    try( "Both", L"shell32", LOAD_WITH_ALTERED_SEARCH_PATH | LOAD_LIBRARY_SEARCH_SYSTEM32 );
    return 0;
}
