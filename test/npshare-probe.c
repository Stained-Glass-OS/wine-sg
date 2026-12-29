/* npshare-probe: looks into Notepad for test/npshare-gate.sh.
 *   state          "ms=N tabs=N cur=N title=[T] pane=[P]" and a line per tab: "tab I opening=N modified=N enc=N text=[T]"
 *                  (line ends as "|"); ms: how long the window took to answer
 *   cmd ID...      menu commands, one after the other
 *   type TEXT      as typed in the window with the focus in Notepad
 *   close          WM_CLOSE; then how long the process lived: "gone ms=N" */
#include <windows.h>
#include <stdio.h>

static HWND main_window(void)
{
    HWND w = NULL;
    int i;
    for (i = 0; i < 100 && !(w = FindWindowW( L"Notepad", NULL )); i++) Sleep( 100 );
    return w;
}

static void line_ends( WCHAR *s )
{
    WCHAR *d = s;
    for (; *s; s++) if (*s == '\r' && s[1] == '\n') continue; else *d++ = *s == '\n' || *s == '\r' ? '|' : *s;
    *d = 0;
}

int wmain( int argc, WCHAR **argv )
{
    HWND w = main_window(), pane;
    WCHAR text[4096], title[256];
    char out[8192];
    DWORD_PTR res;
    int i, n;

    if (!w || argc < 2) { puts( "no window" ); return 1; }
    if (!lstrcmpW( argv[1], L"state" ))
    {
        DWORD t = GetTickCount();
        if (!SendMessageTimeoutW( w, WM_APP + 0x51, 0, 0, SMTO_NORMAL, 20000, &res )) { puts( "dead" ); return 1; }
        t = GetTickCount() - t;
        n = res;
        GetWindowTextW( w, title, 256 );
        pane = FindWindowExW( w, NULL, L"SgNotepadPane", NULL );
        text[0] = 0;
        if (pane && IsWindowVisible( pane )) SendMessageW( pane, WM_GETTEXT, 4096, (LPARAM)text );
        line_ends( text );
        WideCharToMultiByte( CP_UTF8, 0, text, -1, out, sizeof(out), NULL, NULL );
        printf( "ms=%lu tabs=%d cur=%d title=[%ls] pane=[%s]\n", t, n, (int)SendMessageW( w, WM_APP + 0x52, 0, 0 ), title, out );
        for (i = 0; i < n; i++)
        {
            text[0] = 0;
            SendMessageW( (HWND)SendMessageW( w, WM_APP + 0x53, i, 0 ), WM_GETTEXT, 4096, (LPARAM)text );
            line_ends( text );
            WideCharToMultiByte( CP_UTF8, 0, text, -1, out, sizeof(out), NULL, NULL );
            printf( "tab %d opening=%d modified=%d enc=%d text=[%s]\n", i, (int)SendMessageW( w, WM_APP + 0x56, i, 0 ),
                    (int)SendMessageW( w, WM_APP + 0x54, i, 0 ), LOWORD( SendMessageW( w, WM_APP + 0x55, i, 0 ) ), out );
        }
    }
    else if (!lstrcmpW( argv[1], L"cmd" ))
        for (i = 2; i < argc; i++) SendMessageTimeoutW( w, WM_COMMAND, wcstoul( argv[i], NULL, 0 ), 0, SMTO_NORMAL, 3000, &res );
    else if (!lstrcmpW( argv[1], L"type" ))
    {
        GUITHREADINFO info = { sizeof(info) };
        const WCHAR *p;
        GetGUIThreadInfo( GetWindowThreadProcessId( w, NULL ), &info );
        for (p = argv[2]; *p; p++) PostMessageW( info.hwndFocus ? info.hwndFocus : w, WM_CHAR, *p, 1 );
        Sleep( 300 );
    }
    else if (!lstrcmpW( argv[1], L"close" ))
    {
        DWORD pid, t = GetTickCount();
        HANDLE process;
        GetWindowThreadProcessId( w, &pid );
        process = OpenProcess( SYNCHRONIZE, FALSE, pid );
        PostMessageW( w, WM_CLOSE, 0, 0 );
        i = WaitForSingleObject( process, 15000 );
        printf( "%s ms=%lu\n", i ? "still there" : "gone", GetTickCount() - t );
    }
    return 0;
}
