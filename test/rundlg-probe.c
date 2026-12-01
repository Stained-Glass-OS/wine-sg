/* rundlg-probe (test/rundlg-gate.sh):
 *   rundlg-probe run TEXT    opens the Run box (shell32 RunFileDlg, as Win+R), types TEXT and presses OK;
 *                            prints "ran" when the box closed (it started what was typed) or
 *                            "error=<the message box's text>" (and closes the box)
 *   rundlg-probe pos         (i1311) with a work area of the main display that leaves 60 px on the left and
 *                            100 px at the bottom, opens the Run box: prints "box=L,T,R,B work=L,T,R,B"
 *   rundlg-probe args OUT ARGS...  (the program run) writes its working folder and arguments to OUT */
#include <windows.h>
#include <stdio.h>

static DWORD WINAPI run_box( void *arg )
{
    void (WINAPI *run_file_dlg)( HWND, HICON, const WCHAR *, const WCHAR *, const WCHAR *, UINT ) =
        (void *)GetProcAddress( LoadLibraryW( L"shell32.dll" ), (const char *)61 );
    if (run_file_dlg) run_file_dlg( NULL, NULL, NULL, NULL, NULL, 0 );
    return 0;
}

static HWND find_box( const WCHAR *except_text )
{
    HWND w = NULL;
    while ((w = FindWindowExW( NULL, w, L"#32770", NULL )))
        if (IsWindowVisible( w ) && GetDlgItem( w, 12298 )) return w;
    return NULL;
}

static BOOL CALLBACK find_msg( HWND w, LPARAM lp )
{
    WCHAR cls[16];
    if (IsWindowVisible( w ) && GetClassNameW( w, cls, 16 ) && !lstrcmpW( cls, L"#32770" ) && !GetDlgItem( w, 12298 ) &&
        GetDlgItem( w, 0xffff )) { *(HWND *)lp = w; return FALSE; }
    return TRUE;
}

int wmain( int argc, WCHAR **argv )
{
    if (argc >= 3 && !lstrcmpW( argv[1], L"args" ))
    {
        FILE *f = _wfopen( argv[2], L"w" );
        WCHAR cwd[MAX_PATH];
        int i;
        GetCurrentDirectoryW( MAX_PATH, cwd );
        fwprintf( f, L"cwd=%ls\n", cwd );
        for (i = 3; i < argc; i++) fwprintf( f, L"arg=%ls\n", argv[i] );
        fclose( f );
        return 0;
    }
    if (argc >= 2 && !lstrcmpW( argv[1], L"pos" ))
    {
        MONITORINFO mi = { sizeof(mi) };
        POINT origin = { 0, 0 };
        RECT work, box;
        HANDLE th;
        HWND w = NULL;
        int i;

        GetMonitorInfoW( MonitorFromPoint( origin, MONITOR_DEFAULTTOPRIMARY ), &mi );
        work = mi.rcMonitor;
        work.left += 60; work.bottom -= 100;
        SystemParametersInfoW( SPI_SETWORKAREA, 0, &work, 0 );
        GetMonitorInfoW( MonitorFromPoint( origin, MONITOR_DEFAULTTOPRIMARY ), &mi );
        th = CreateThread( NULL, 0, run_box, NULL, 0, NULL );
        for (i = 0; i < 100 && !(w = find_box( NULL )); i++) Sleep( 100 );
        if (!w) { printf( "nobox\n" ); return 1; }
        Sleep( 300 );
        GetWindowRect( w, &box );
        printf( "box=%ld,%ld,%ld,%ld work=%ld,%ld,%ld,%ld\n", box.left, box.top, box.right, box.bottom,
                mi.rcWork.left, mi.rcWork.top, mi.rcWork.right, mi.rcWork.bottom );
        PostMessageW( w, WM_COMMAND, IDCANCEL, 0 );
        WaitForSingleObject( th, 5000 );
        SystemParametersInfoW( SPI_SETWORKAREA, 0, &mi.rcMonitor, 0 );
        return 0;
    }
    if (argc >= 3 && !lstrcmpW( argv[1], L"run" ))
    {
        HANDLE th = CreateThread( NULL, 0, run_box, NULL, 0, NULL );
        HWND box = NULL, msg = NULL;
        int i;
        for (i = 0; i < 100 && !(box = find_box( NULL )); i++) Sleep( 100 );
        if (!box) { printf( "nobox\n" ); return 1; }
        SetDlgItemTextW( box, 12298, argv[2] );
        PostMessageW( box, WM_COMMAND, IDOK, 0 );
        for (i = 0; i < 100; i++)
        {
            if (WaitForSingleObject( th, 100 ) == WAIT_OBJECT_0) { printf( "ran\n" ); return 0; }
            msg = NULL;
            EnumWindows( find_msg, (LPARAM)&msg );
            if (msg)
            {
                WCHAR text[256] = L"";
                GetDlgItemTextW( msg, 0xffff, text, 256 );
                printf( "error=%ls\n", text );
                PostMessageW( msg, WM_COMMAND, IDOK, 0 );
                Sleep( 300 );
                PostMessageW( box, WM_COMMAND, IDCANCEL, 0 );
                WaitForSingleObject( th, 5000 );
                return 0;
            }
        }
        printf( "timeout\n" );
        return 1;
    }
    return 2;
}
