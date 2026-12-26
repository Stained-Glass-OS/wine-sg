/* childenv-probe: what a Linux program, and the Unix side of a Windows one, gets of the environment (wine-sg 8978)
 * childenv-probe run        sets FOO, EDITOR, takes KEEP_NOT away, runs /usr/bin/env
 * childenv-probe block      gives the program an environment block of its own; blockown: one with a display and a bus
 * childenv-probe deep       the same through a second Windows program
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>
#include <string.h>
static void show( const char *name )
{
    static char buf[262144]; DWORD n = 0, got; HANDLE f = CreateFileA( name, GENERIC_READ, 7, NULL, OPEN_EXISTING, 0, NULL );
    while (n < sizeof(buf) - 1 && ReadFile( f, buf + n, min( 4096, sizeof(buf) - 1 - n ), &got, NULL ) && got) n += got;
    for (got = 0; got < n; got++) if (!buf[got]) buf[got] = '\n';
    fwrite( buf, 1, n, stdout );
}
int main( int argc, char **argv )
{
    SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE }; STARTUPINFOA si = { sizeof(si) }; PROCESS_INFORMATION pi;
    char tool[] = "\\\\?\\unix\\usr\\bin\\env", self[MAX_PATH + 16]; HANDLE f; int i;
    if (!strcmp( argv[1], "unixside" )) { show( "\\\\?\\unix\\proc\\self\\environ" ); return 0; }
    if (strcmp( argv[1], "kid" ) && strncmp( argv[1], "block", 5 ))
    {
        SetEnvironmentVariableA( "FOO", "bar" ); SetEnvironmentVariableA( "EDITOR", "nano" );
        SetEnvironmentVariableA( "KEEP_NOT", NULL ); SetEnvironmentVariableA( "LANG", "de_DE.UTF-8" ); SetEnvironmentVariableA( "WINE_HOST_XDG_X", "no" );
    }
    if (!strcmp( argv[1], "deep" ))
    {
        GetModuleFileNameA( NULL, self, MAX_PATH ); strcat( self, " kid" );
        CreateProcessA( NULL, self, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi ); WaitForSingleObject( pi.hProcess, 20000 ); return 0;
    }
    DeleteFileA( "C:\\env.out" );
    f = CreateFileA( "C:\\env.out", GENERIC_WRITE, 7, &sa, CREATE_ALWAYS, 0, NULL );
    si.dwFlags = STARTF_USESTDHANDLES; si.hStdOutput = si.hStdError = f;
    if (!CreateProcessA( tool, tool, NULL, NULL, TRUE, 0, strncmp( argv[1], "block", 5 ) ? NULL : argv[1][5] ? "DBUS_SESSION_BUS_ADDRESS=unix:path=/own\0DISPLAY=:7\0ONLY=this\0" : "ONLY=this\0PATH=C:\\bad\0", NULL, &si, &pi )) printf( "fail %lu\n", GetLastError() );
    CloseHandle( f );
    for (i = 0; i < 50 && GetFileAttributesA( "C:\\env.out" ) != INVALID_FILE_ATTRIBUTES; i++)
    {
        WIN32_FILE_ATTRIBUTE_DATA d; Sleep( 100 );
        if (GetFileAttributesExA( "C:\\env.out", GetFileExInfoStandard, &d ) && d.nFileSizeLow) break;
    }
    Sleep( 200 ); show( "C:\\env.out" ); return 0;
}
