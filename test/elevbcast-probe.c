/* elevbcast-probe: an elevated program's broadcasts reach the person's desktop (patches/sg/8150).
 *
 *   on DESK ARGS...      make the desktop DESK if it is not there and run "ARGS..." on it
 *   listen NAME SECONDS  a hidden top-level window; every WM_SETTINGCHANGE (its string) and
 *                        WM_FONTCHANGE it gets goes to C:\elevbcast-NAME.log; C:\elevbcast-NAME.up
 *                        once it is listening
 *   desks                each desktop of the window station: can it be opened to list its windows,
 *                        and how many top-level windows it has
 *   send TAG HEX         HWND_BROADCAST: WM_SETTINGCHANGE "TAG" sent (SendMessageTimeout), and
 *                        WM_FONTCHANGE posted with wParam HEX, as setx and font installers do */
#include <windows.h>
#include <stdio.h>

static FILE *logf;

static LRESULT CALLBACK proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_SETTINGCHANGE && lp)
    {
        fprintf( logf, "setting %ls\n", (const WCHAR *)lp );
        fflush( logf );
        return 0;
    }
    if (msg == WM_FONTCHANGE)
    {
        fprintf( logf, "font %04lx\n", (unsigned long)wp );
        fflush( logf );
        return 0;
    }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static int do_listen( const WCHAR *name, int seconds )
{
    WCHAR path[MAX_PATH];
    WNDCLASSW wc = { 0 };
    HWND hwnd;
    MSG msg;
    DWORD end;
    FILE *f;

    _snwprintf( path, MAX_PATH, L"C:\\elevbcast-%ls.log", name );
    if (!(logf = _wfopen( path, L"w" ))) return 1;
    wc.lpfnWndProc = proc;
    wc.lpszClassName = L"elevbcast";
    RegisterClassW( &wc );
    hwnd = CreateWindowW( L"elevbcast", name, WS_OVERLAPPED, 0, 0, 10, 10, NULL, NULL, NULL, NULL );
    if (!hwnd) { fprintf( logf, "nowindow %lu\n", GetLastError() ); fclose( logf ); return 1; }
    {
        WCHAR own[MAX_PATH] = L"";
        GetUserObjectInformationW( GetThreadDesktop( GetCurrentThreadId() ), UOI_NAME, own, sizeof(own), NULL );
        fprintf( logf, "desk %ls\n", own );
        fflush( logf );
    }
    _snwprintf( path, MAX_PATH, L"C:\\elevbcast-%ls.up", name );
    if ((f = _wfopen( path, L"w" ))) { fprintf( f, "%p\n", hwnd ); fclose( f ); }
    end = GetTickCount() + seconds * 1000;
    while ((int)(end - GetTickCount()) > 0)
    {
        MsgWaitForMultipleObjects( 0, NULL, FALSE, 100, QS_ALLINPUT );
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
    }
    fclose( logf );
    return 0;
}

static int on( int argc, WCHAR **argv )
{
    WCHAR cmd[2048], self[MAX_PATH], name[96];
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    HDESK desk;
    int i, n;

    if (!(desk = OpenDesktopW( argv[2], 0, FALSE, GENERIC_ALL )) &&
        !(desk = CreateDesktopW( argv[2], NULL, NULL, 0, GENERIC_ALL, NULL )))
    {
        printf( "nodesktop %lu\n", GetLastError() );
        return 1;
    }
    GetModuleFileNameW( NULL, self, MAX_PATH );
    n = _snwprintf( cmd, ARRAYSIZE(cmd), L"\"%ls\"", self );
    for (i = 3; i < argc && n > 0 && n < ARRAYSIZE(cmd) - 64; i++)
        n += _snwprintf( cmd + n, ARRAYSIZE(cmd) - n, L" %ls", argv[i] );
    _snwprintf( name, ARRAYSIZE(name), L"WinSta0\\%ls", argv[2] );
    si.lpDesktop = name;
    if (!CreateProcessW( NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi ))
    {
        printf( "nochild %lu\n", GetLastError() );
        return 1;
    }
    WaitForSingleObject( pi.hProcess, INFINITE );
    return 0;
}

static BOOL CALLBACK count_window( HWND hwnd, LPARAM lp )
{
    (*(int *)lp)++;
    return TRUE;
}

static BOOL CALLBACK show_desktop( WCHAR *name, LPARAM lp )
{
    HDESK desk = OpenDesktopW( name, 0, FALSE, DESKTOP_ENUMERATE | DESKTOP_READOBJECTS );
    int n = 0;

    if (desk) EnumDesktopWindows( desk, count_window, (LPARAM)&n );
    printf( "desk %ls open %d windows %d err %lu\n", name, desk != NULL, n, desk ? 0 : GetLastError() );
    if (desk) CloseDesktop( desk );
    return TRUE;
}

static int desks(void)
{
    WCHAR own[MAX_PATH] = L"";
    GetUserObjectInformationW( GetThreadDesktop( GetCurrentThreadId() ), UOI_NAME, own, sizeof(own), NULL );
    printf( "own %ls\n", own );
    EnumDesktopsW( GetProcessWindowStation(), show_desktop, 0 );
    return 0;
}

static int do_send( const WCHAR *tag, WPARAM wp )
{
    DWORD_PTR res;
    printf( "sent %d\n", !!SendMessageTimeoutW( HWND_BROADCAST, WM_SETTINGCHANGE, 0, (LPARAM)tag,
                                                SMTO_ABORTIFHUNG, 3000, &res ) );
    printf( "posted %d\n", PostMessageW( HWND_BROADCAST, WM_FONTCHANGE, wp, 0 ) );
    Sleep( 1000 );
    return 0;
}

int wmain( int argc, WCHAR **argv )
{
    if (argc > 3 && !wcscmp( argv[1], L"on" )) return on( argc, argv );
    if (argc > 3 && !wcscmp( argv[1], L"listen" )) return do_listen( argv[2], _wtoi( argv[3] ) );
    if (argc > 1 && !wcscmp( argv[1], L"desks" )) return desks();
    if (argc > 3 && !wcscmp( argv[1], L"send" )) return do_send( argv[2], wcstoul( argv[3], NULL, 16 ) );
    printf( "usage: on DESK ARGS... | listen NAME SECONDS | desks | send TAG HEX\n" );
    return 2;
}
