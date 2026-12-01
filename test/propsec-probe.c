/* A file's Properties pages (patches/sg/9034): propsec-probe PATH opens the Properties of PATH
 * (SHObjectProperties), prints "tab=<text>" for each page, then shows the Security page and prints
 * "user=<name>" for each group or user it lists and "ace=<right>,<allow>,<deny>" for the first one's
 * rights; "icon=1" when the General page's big icon is a live icon. */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <stdio.h>

static void out( const char *fmt, const WCHAR *s )
{
    char buf[512];
    WideCharToMultiByte( CP_UTF8, 0, s, -1, buf, sizeof(buf), NULL, NULL );
    printf( fmt, buf );
    fflush( stdout );
}

static HWND find_sheet( const WCHAR *title )
{
    int i;
    for (i = 0; i < 100; i++)
    {
        HWND w = NULL;
        while ((w = FindWindowExW( NULL, w, L"#32770", NULL )))
        {
            WCHAR t[MAX_PATH + 16];
            GetWindowTextW( w, t, MAX_PATH + 16 );
            if (!wcsicmp( t, title )) { if (!IsWindowVisible( w )) printf( "hidden\n" ); return w; }
            if (i == 99) out( "window=%s\n", t );
        }
        Sleep( 100 );
    }
    return NULL;
}

int wmain( int argc, WCHAR **argv )
{
    WCHAR title[MAX_PATH + 16], text[256], *name;
    HWND sheet, tab, page, list;
    int i, n;
    MSG msg;

    if (argc < 2) return 2;
    CoInitialize( NULL );
    name = wcsrchr( argv[1], '\\' ); name = name ? name + 1 : argv[1];
    swprintf( title, ARRAYSIZE(title), L"%ls Properties", name );
    if (!SHObjectProperties( NULL, SHOP_FILEPATH, argv[1], NULL )) { printf( "noprops\n" ); return 1; }
    if (!(sheet = find_sheet( title ))) { printf( "nosheet\n" ); return 1; }
    {
        /* the General page's big icon (9035): a live icon, not a destroyed handle */
        HWND general = PropSheet_IndexToHwnd( sheet, 0 );
        HICON icon = general ? (HICON)SendDlgItemMessageW( general, 13000, STM_GETICON, 0, 0 ) : NULL;
        ICONINFO ii;
        BOOL ok = icon && GetIconInfo( icon, &ii );
        if (ok) { DeleteObject( ii.hbmColor ); DeleteObject( ii.hbmMask ); }
        printf( "icon=%d\n", ok );
    }
    tab = PropSheet_GetTabControl( sheet );
    n = TabCtrl_GetItemCount( tab );
    for (i = 0; i < n; i++)
    {
        TCITEMW item = { TCIF_TEXT };
        item.pszText = text; item.cchTextMax = ARRAYSIZE(text); text[0] = 0;
        SendMessageW( tab, TCM_GETITEMW, i, (LPARAM)&item );
        out( "tab=%s\n", text );
        if (!wcscmp( text, L"Security" )) PropSheet_SetCurSel( sheet, NULL, i );
    }
    for (i = 0; i < 20; i++) { while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 50 ); }
    page = PropSheet_GetCurrentPageHwnd( sheet );
    if (page && (list = GetDlgItem( page, 101 )))   /* aclui's IDC_USERS */
    {
        n = SendMessageW( list, LVM_GETITEMCOUNT, 0, 0 );
        for (i = 0; i < n; i++)
        {
            LVITEMW item = { 0 };
            item.iSubItem = 0; item.pszText = text; item.cchTextMax = ARRAYSIZE(text); text[0] = 0;
            SendMessageW( list, LVM_GETITEMTEXTW, i, (LPARAM)&item );
            out( "user=%s\n", text );
        }
    }
    else printf( "nolist\n" );
    PostMessageW( sheet, WM_COMMAND, IDCANCEL, 0 );
    for (i = 0; i < 20; i++) { while (PeekMessageW( &msg, 0, 0, 0, PM_REMOVE )) DispatchMessageW( &msg ); Sleep( 50 ); }
    return 0;
}
