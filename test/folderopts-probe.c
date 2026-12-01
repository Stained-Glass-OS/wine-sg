/* folderopts-probe: File Explorer Options reaching the shell (patches/sg/8650,
 * 8651), for test/folderopts-gate.sh.
 *
 *   folderopts-probe get                 SHGetSetSettings / SHGetSettings as
 *                                        a program sees them: dblclick= ext=
 *                                        hidden= superhidden= statusbar=
 *   folderopts-probe set single|double   SHGetSetSettings(SSF_DOUBLECLICKINWEBVIEW, TRUE)
 *   folderopts-probe set-view            SHGetSetSettings: show hidden, show
 *                                        extensions, no status bar
 *   folderopts-probe click DIR NAME      an ExplorerBrowser on DIR (as a program's
 *                                        own file view, or a file dialog's) gets one
 *                                        click on NAME: where=<the folder it shows after>
 *   folderopts-probe enter TITLE         File Explorer's window TITLE: its view's
 *                                        first item opened with Enter (Home, Return)
 *   folderopts-probe windows             the File Explorer windows' titles: title=...
 *   folderopts-probe status TITLE        status=shown|hidden (its status bar)
 *   folderopts-probe announce            WM_SETTINGCHANGE "ShellState", as File
 *                                        Explorer Options sends it
 *   (copied as standin.exe)              a stand-in Control Panel: records its
 *                                        command line in C:\standin.log
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdio.h>

#ifndef SSF_SHOWSUPERHIDDEN
#define SSF_SHOWSUPERHIDDEN 0x00040000
#endif
#ifndef SSF_SHOWSTATUSBAR
#define SSF_SHOWSTATUSBAR 0x04000000
#endif

static void get(void)
{
    SHELLSTATEW ss = { 0 };
    SHELLFLAGSTATE fs = { 0 };
    SHGetSetSettings( &ss, SSF_DOUBLECLICKINWEBVIEW | SSF_SHOWEXTENSIONS | SSF_SHOWALLOBJECTS | SSF_SHOWSUPERHIDDEN |
                      SSF_SHOWSTATUSBAR | SSF_NOCONFIRMRECYCLE, FALSE );
    SHGetSettings( &fs, SSF_DOUBLECLICKINWEBVIEW | SSF_SHOWEXTENSIONS | SSF_SHOWALLOBJECTS );
    printf( "dblclick=%d ext=%d hidden=%d superhidden=%d statusbar=%d noconfirm=%d flagstate=%d/%d/%d\n",
            !!ss.fDoubleClickInWebView, !!ss.fShowExtensions, !!ss.fShowAllObjects, !!ss.fShowSuperHidden,
            !!ss.fShowStatusBar, !!ss.fNoConfirmRecycle,
            !!fs.fDoubleClickInWebView, !!fs.fShowExtensions, !!fs.fShowAllObjects );
}

/* ---- an ExplorerBrowser of our own --------------------------------------------------- */
static LRESULT CALLBACK host_proc( HWND hwnd, UINT msg, WPARAM wp, LPARAM lp )
{
    return DefWindowProcW( hwnd, msg, wp, lp );
}

static void pump( DWORD ms )
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW( &msg, NULL, 0, 0, PM_REMOVE )) { TranslateMessage( &msg ); DispatchMessageW( &msg ); }
        Sleep( 20 );
    }
}

static BOOL CALLBACK find_list( HWND hwnd, LPARAM lp )
{
    WCHAR cls[64];
    GetClassNameW( hwnd, cls, 64 );
    if (!lstrcmpW( cls, L"SysListView32" ) && IsWindowVisible( hwnd )) { *(HWND *)lp = hwnd; return FALSE; }
    return TRUE;
}

static void where( IExplorerBrowser *eb )
{
    IFolderView *fv;
    IPersistFolder2 *pf;
    ITEMIDLIST *pidl;
    WCHAR path[MAX_PATH] = L"?";
    if (SUCCEEDED(IExplorerBrowser_GetCurrentView( eb, &IID_IFolderView, (void **)&fv )))
    {
        if (SUCCEEDED(IFolderView_GetFolder( fv, &IID_IPersistFolder2, (void **)&pf )))
        {
            if (SUCCEEDED(IPersistFolder2_GetCurFolder( pf, &pidl ))) { SHGetPathFromIDListW( pidl, path ); CoTaskMemFree( pidl ); }
            IPersistFolder2_Release( pf );
        }
        IFolderView_Release( fv );
    }
    wprintf( L"where=%ls\n", path );
}

static int click( const WCHAR *dir, const WCHAR *name )
{
    WNDCLASSW wc = { 0 };
    IExplorerBrowser *eb;
    FOLDERSETTINGS fs = { FVM_DETAILS, 0 };
    RECT rc = { 0, 0, 600, 400 }, item;
    ITEMIDLIST *pidl;
    HWND host, list = NULL;
    LVFINDINFOW fi = { LVFI_STRING };
    int i;

    CoInitialize( NULL );
    wc.lpfnWndProc = host_proc; wc.lpszClassName = L"folderopts-host"; wc.hInstance = GetModuleHandleW( NULL );
    RegisterClassW( &wc );
    host = CreateWindowW( L"folderopts-host", L"folderopts host", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 640, 480,
                          NULL, NULL, NULL, NULL );
    if (FAILED(CoCreateInstance( &CLSID_ExplorerBrowser, NULL, CLSCTX_INPROC_SERVER, &IID_IExplorerBrowser, (void **)&eb )))
    { printf( "no ExplorerBrowser\n" ); return 1; }
    IExplorerBrowser_Initialize( eb, host, &rc, &fs );
    pidl = ILCreateFromPathW( dir );
    IExplorerBrowser_BrowseToIDList( eb, pidl, SBSP_ABSOLUTE );
    ILFree( pidl );
    pump( 1500 );
    EnumChildWindows( host, find_list, (LPARAM)&list );
    if (!list) { printf( "no list view\n" ); return 1; }
    fi.psz = name;
    i = (int)SendMessageW( list, LVM_FINDITEMW, -1, (LPARAM)&fi );
    if (i < 0) { wprintf( L"no item %ls\n", name ); where( eb ); return 1; }
    item.left = LVIR_LABEL;
    SendMessageW( list, LVM_GETITEMRECT, i, (LPARAM)&item );
    SetForegroundWindow( host );
    SendMessageW( list, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM( item.left + 4, (item.top + item.bottom) / 2 ) );
    SendMessageW( list, WM_LBUTTONUP, 0, MAKELPARAM( item.left + 4, (item.top + item.bottom) / 2 ) );
    pump( 1500 );
    where( eb );
    IExplorerBrowser_Destroy( eb );
    DestroyWindow( host );
    return 0;
}

/* ---- File Explorer's windows ---------------------------------------------------------- */
static BOOL CALLBACK list_windows( HWND hwnd, LPARAM lp )
{
    WCHAR cls[64], title[MAX_PATH];
    GetClassNameW( hwnd, cls, 64 );
    if (lstrcmpW( cls, L"ExplorerWClass" ) || !IsWindowVisible( hwnd )) return TRUE;
    GetWindowTextW( hwnd, title, MAX_PATH );
    if (!lp) wprintf( L"title=%ls\n", title );
    else if (!lstrcmpW( title, ((WCHAR **)lp)[0] )) { ((HWND *)lp)[1] = hwnd; return FALSE; }
    return TRUE;
}

static HWND find_window( const WCHAR *title )
{
    void *ctx[2] = { (void *)title, NULL };
    int i;
    for (i = 0; i < 100 && !ctx[1]; i++) { EnumWindows( list_windows, (LPARAM)ctx ); if (!ctx[1]) Sleep( 200 ); }
    return ctx[1];
}

static BOOL CALLBACK find_status( HWND hwnd, LPARAM lp )
{
    WCHAR cls[64];
    GetClassNameW( hwnd, cls, 64 );
    if (!lstrcmpW( cls, L"SGExplorerStatusBar" )) { *(HWND *)lp = hwnd; return FALSE; }
    return TRUE;
}

int wmain( int argc, WCHAR **argv )
{
    WCHAR self[MAX_PATH];
    GetModuleFileNameW( NULL, self, MAX_PATH );
    if (wcsstr( self, L"standin.exe" ))
    {
        FILE *f = _wfopen( L"C:\\standin.log", L"a" );
        fwprintf( f, L"cmdline=%ls\n", GetCommandLineW() );
        fclose( f );
        return 0;
    }
    if (argc >= 2 && !lstrcmpW( argv[1], L"get" )) { get(); return 0; }
    if (argc >= 3 && !lstrcmpW( argv[1], L"set" ))
    {
        SHELLSTATEW ss = { 0 };
        ss.fDoubleClickInWebView = !lstrcmpW( argv[2], L"double" );
        SHGetSetSettings( &ss, SSF_DOUBLECLICKINWEBVIEW, TRUE );
        return 0;
    }
    if (argc >= 2 && !lstrcmpW( argv[1], L"set-view" ))
    {
        SHELLSTATEW ss = { 0 };
        ss.fShowAllObjects = TRUE; ss.fShowExtensions = TRUE; ss.fShowStatusBar = FALSE;
        SHGetSetSettings( &ss, SSF_SHOWALLOBJECTS | SSF_SHOWEXTENSIONS | SSF_SHOWSTATUSBAR, TRUE );
        return 0;
    }
    if (argc >= 4 && !lstrcmpW( argv[1], L"click" )) return click( argv[2], argv[3] );
    if (argc >= 3 && !lstrcmpW( argv[1], L"enter" ))
    {
        HWND w = find_window( argv[2] ), list = NULL;
        if (!w) { wprintf( L"no window %ls\n", argv[2] ); return 1; }
        EnumChildWindows( w, find_list, (LPARAM)&list );
        if (!list) { printf( "no list view\n" ); return 1; }
        SetForegroundWindow( w );
        SetFocus( list );
        PostMessageW( list, WM_KEYDOWN, VK_HOME, 0 );
        PostMessageW( list, WM_KEYUP, VK_HOME, 0xc0000001 );
        Sleep( 500 );
        PostMessageW( list, WM_KEYDOWN, VK_RETURN, 0 );
        PostMessageW( list, WM_KEYUP, VK_RETURN, 0xc0000001 );
        printf( "entered\n" );
        return 0;
    }
    if (argc >= 2 && !lstrcmpW( argv[1], L"windows" )) { EnumWindows( list_windows, 0 ); return 0; }
    if (argc >= 3 && !lstrcmpW( argv[1], L"status" ))
    {
        HWND w = find_window( argv[2] ), st = NULL;
        if (!w) { wprintf( L"no window %ls\n", argv[2] ); return 1; }
        EnumChildWindows( w, find_status, (LPARAM)&st );
        printf( "status=%s\n", st && IsWindowVisible( st ) ? "shown" : "hidden" );
        return 0;
    }
    if (argc >= 2 && !lstrcmpW( argv[1], L"announce" ))
    {
        DWORD_PTR r;
        SendMessageTimeoutW( HWND_BROADCAST, WM_SETTINGCHANGE, 0, (LPARAM)L"ShellState", SMTO_ABORTIFHUNG, 5000, &r );
        return 0;
    }
    printf( "usage\n" );
    return 2;
}
