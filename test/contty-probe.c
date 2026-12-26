/* contty-probe: a graphical program starts cmd in a pseudo console without giving it handles (wine-sg 8991):
 * it reads and writes the console, whatever this program's own standard handles are. Prints what the console showed,
 * then whether cmd still runs. SPDX-License-Identifier: LGPL-2.1-or-later */
#define _WIN32_WINNT 0x0A00
#define NTDDI_VERSION 0x0A000006
#include <windows.h>
#include <stdio.h>
#include <string.h>
int main(void)
{
    HANDLE in_r, in_w, out_r, out_w, log; HPCON con; COORD size = { 80, 25 }; SIZE_T n = 0; STARTUPINFOEXW si = { { sizeof(si) } }; PROCESS_INFORMATION pi;
    WCHAR cmd[] = L"cmd.exe /k echo from-cmd"; char buf[16384]; DWORD got, total = 0, i, avail;
    HRESULT (WINAPI *create)(COORD, HANDLE, HANDLE, DWORD, HPCON *) = (void *)GetProcAddress( GetModuleHandleA( "kernel32" ), "CreatePseudoConsole" );
    log = CreateFileA( "C:\\contty.log", GENERIC_WRITE, 7, NULL, CREATE_ALWAYS, 0, NULL );
#define SAY(...) do { char t[256]; DWORD w; WriteFile( log, t, sprintf( t, __VA_ARGS__ ), &w, NULL ); } while (0)
    CreatePipe( &in_r, &in_w, NULL, 0 ); CreatePipe( &out_r, &out_w, NULL, 0 );
    if (!create || create( size, in_r, out_w, 0, &con )) { SAY( "no pseudo console\n" ); return 1; }
    InitializeProcThreadAttributeList( NULL, 1, 0, &n ); si.lpAttributeList = HeapAlloc( GetProcessHeap(), 0, n );
    InitializeProcThreadAttributeList( si.lpAttributeList, 1, 0, &n );
    UpdateProcThreadAttribute( si.lpAttributeList, 0, 0x00020016 /* PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE */, con, sizeof(con), NULL, NULL );
    if (!CreateProcessW( NULL, cmd, NULL, NULL, FALSE, EXTENDED_STARTUPINFO_PRESENT, NULL, NULL, &si.StartupInfo, &pi )) { SAY( "error %lu\n", GetLastError() ); return 1; }
    Sleep( 3000 ); WriteFile( in_w, "echo typed-%OS%\r", 16, &got, NULL );
    for (i = 0; i < 40; i++)
    {
        while (PeekNamedPipe( out_r, NULL, 0, NULL, &avail, NULL ) && avail && total < sizeof(buf) - 1 && ReadFile( out_r, buf + total, min( avail, sizeof(buf) - 1 - total ), &got, NULL )) total += got;
        Sleep( 100 );
    }
    buf[total] = 0;
    SAY( "shown=%d\ntyped=%d\nruns=%d\n", !!strstr( buf, "from-cmd" ), !!strstr( buf, "typed-Windows_NT" ), WaitForSingleObject( pi.hProcess, 0 ) == WAIT_TIMEOUT );
    return 0;
}
