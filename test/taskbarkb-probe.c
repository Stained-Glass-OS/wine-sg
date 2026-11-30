/* taskbarkb-probe (test/taskbarkb-gate.sh):
 *   taskbarkb-probe focus     where the keyboard is on the taskbar (the shell's SgKeyboardFocus):
 *                             "focus=button title=<its window's title>", "focus=icon", "focus=none"
 *   taskbarkb-probe peek      "peek=1" while the desktop peek (SgDesktopPeek) shows, else "peek=0"
 *   taskbarkb-probe icon LOG  a notification-area icon (version 4) for 60 s; each callback goes to LOG
 *                             as "msg=0x..." (its low word)
 *   taskbarkb-probe assist    Snap Assist (SgSnapAssist): "assist=COUNT rect=l,t,r,b" or "assist=0"
 *   taskbarkb-probe menu      shell32's item menu: the text of its Create shortcut command
 *   taskbarkb-probe foldermenu PATH   a folder's or drive's context menu, its first items: "items=A|B|C|D" */
#include <windows.h>
#define COBJMACROS
#include <shellapi.h>
#include <shlobj.h>
#include <stdio.h>

static FILE *icon_log;

static LRESULT CALLBACK icon_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    if (msg == WM_APP + 7 && icon_log) { fprintf( icon_log, "msg=0x%x\n", LOWORD(lp) ); fflush( icon_log ); return 0; }
    return DefWindowProcW( hwnd, msg, wp, lp );
}

int main( int argc, char **argv )
{
    if (argc > 1 && !strcmp( argv[1], "focus" ))
    {
        HWND tray = FindWindowW( L"Shell_TrayWnd", NULL ), f = tray ? GetPropW( tray, L"SgKeyboardFocus" ) : NULL;
        WCHAR cls[64] = L"", title[128] = L"";
        if (!f) { printf( "focus=none\n" ); return 0; }
        GetClassNameW( f, cls, 64 );
        if (!lstrcmpiW( cls, L"Button" ))
        {
            GetWindowTextW( (HWND)GetWindowLongPtrW( f, GWLP_ID ), title, 128 );
            printf( "focus=button title=%ls\n", title );
        }
        else printf( "focus=icon\n" );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "peek" ))
    {
        HWND p = FindWindowW( L"SgDesktopPeek", NULL );
        printf( "peek=%d\n", p && IsWindowVisible( p ) );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "assist" ))
    {
        HWND a = FindWindowW( L"SgSnapAssist", NULL );
        RECT r;
        if (!a || !IsWindowVisible( a )) { printf( "assist=0\n" ); return 0; }
        GetWindowRect( a, &r );
        printf( "assist=%d rect=%ld,%ld,%ld,%ld\n", (int)(INT_PTR)GetPropW( a, L"SgSnapAssistCount" ), r.left, r.top, r.right, r.bottom );
        return 0;
    }
    if (argc > 1 && !strcmp( argv[1], "menu" ))
    {
        HMENU m = LoadMenuW( LoadLibraryW( L"shell32.dll" ), MAKEINTRESOURCEW( 144 ) );
        WCHAR text[64] = L"";
        if (m) GetMenuStringW( GetSubMenu( m, 0 ), 0x7051 /* FCIDM_SHVIEW_CREATELINK */, text, 64, MF_BYCOMMAND );
        printf( "menu=%ls\n", text );
        return 0;
    }
    if (argc > 2 && !strcmp( argv[1], "foldermenu" ))
    {
        WCHAR path[MAX_PATH], text[128];
        ITEMIDLIST *pidl;
        const ITEMIDLIST *child;
        IShellFolder *parent;
        IContextMenu *cm;
        HMENU m = CreatePopupMenu();
        int i, n;
        CoInitialize( NULL );
        MultiByteToWideChar( CP_ACP, 0, argv[2], -1, path, MAX_PATH );
        if (FAILED(SHParseDisplayName( path, NULL, &pidl, 0, NULL )) ||
            FAILED(SHBindToParent( pidl, &IID_IShellFolder, (void **)&parent, &child )) ||
            FAILED(IShellFolder_GetUIObjectOf( parent, NULL, 1, &child, &IID_IContextMenu, NULL, (void **)&cm )))
        { printf( "items=<none>\n" ); return 1; }
        IContextMenu_QueryContextMenu( cm, m, 0, 1, 0x7fff, CMF_NORMAL );
        printf( "items=" );
        for (i = 0, n = 0; i < GetMenuItemCount( m ) && n < 4; i++)
        {
            if (!GetMenuStringW( m, i, text, 128, MF_BYPOSITION )) continue;
            printf( "%s%ls", n++ ? "|" : "", text );
        }
        printf( "\n" );
        return 0;
    }
    if (argc > 2 && !strcmp( argv[1], "icon" ))
    {
        WNDCLASSW wc = { 0 };
        NOTIFYICONDATAW nid = { sizeof(nid) };
        DWORD end = GetTickCount() + 60000;
        MSG msg;
        icon_log = fopen( argv[2], "w" );
        wc.lpfnWndProc = icon_proc; wc.lpszClassName = L"TbkbIcon";
        RegisterClassW( &wc );
        nid.hWnd = CreateWindowW( L"TbkbIcon", L"icon", 0, 0, 0, 0, 0, HWND_MESSAGE, NULL, NULL, NULL );
        nid.uID = 1;
        nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
        nid.uCallbackMessage = WM_APP + 7;
        nid.hIcon = LoadIconW( NULL, (const WCHAR *)IDI_INFORMATION );
        lstrcpyW( nid.szTip, L"Keyboard Probe" );
        Shell_NotifyIconW( NIM_ADD, &nid );
        nid.uVersion = NOTIFYICON_VERSION_4;
        Shell_NotifyIconW( NIM_SETVERSION, &nid );
        fprintf( icon_log, "ready\n" ); fflush( icon_log );
        while (GetTickCount() < end)
        {
            while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg );
            Sleep( 20 );
        }
        Shell_NotifyIconW( NIM_DELETE, &nid );
        return 0;
    }
    return 2;
}
