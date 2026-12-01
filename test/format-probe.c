/* File Explorer's Format... and SHFormatDrive's dialog (patches/sg/9029, ledger i0931).
 *   menu X        the drive X:'s context menu: prints "item=<text>" for each item
 *   invoke X      runs that menu's Format... item; a thread answers what appears
 *   format X      SHFormatDrive( X ): the dialog is driven -- NTFS (else the last file
 *                 system), label "Data", Start, the warning's OK (Cancel with FORMAT_PROBE_CANCEL set),
 *                 the result's OK, Close
 * Prints what it saw ("caption=", "fs=", "label=", "capacity=", "default=", "warning=",
 * "progress=", "done=", "message=") and "ret=<SHFormatDrive's value>". */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

#define IDC_FMT_CAPACITY 13220
#define IDC_FMT_FS       13221
#define IDC_FMT_LABEL    13223
#define IDC_FMT_START    13225
#define IDC_FMT_PROGRESS 13227
#ifndef PBM_GETPOS
#define PBM_GETPOS (WM_USER + 8)
#endif

static DWORD main_tid;

static void out( const char *fmt, const WCHAR *s )
{
    char buf[1024];
    WideCharToMultiByte( CP_UTF8, 0, s, -1, buf, sizeof(buf), NULL, NULL );
    printf( fmt, buf );
    fflush( stdout );
}

static HWND find_dialog( const WCHAR *prefix, DWORD ms )
{
    DWORD start = GetTickCount();
    while (GetTickCount() - start < ms)
    {
        HWND w = NULL;
        while ((w = FindWindowExW( NULL, w, L"#32770", NULL )))
        {
            WCHAR t[256];
            GetWindowTextW( w, t, 256 );
            if (IsWindowVisible( w ) && !wcsncmp( t, prefix, wcslen( prefix ) ) && GetWindowThreadProcessId( w, NULL ) == main_tid)
                return w;
        }
        Sleep( 50 );
    }
    return NULL;
}

/* a message box of the process (no Format controls): its text */
static HWND find_msgbox( HWND not, WCHAR *text, DWORD ms )
{
    DWORD start = GetTickCount();
    while (GetTickCount() - start < ms)
    {
        HWND w = NULL;
        while ((w = FindWindowExW( NULL, w, L"#32770", NULL )))
        {
            if (w == not || !IsWindowVisible( w ) || GetDlgItem( w, IDC_FMT_FS )) continue;
            if (GetWindowThreadProcessId( w, NULL ) != main_tid) continue;
            text[0] = 0;
            GetDlgItemTextW( w, 0xffff, text, 512 );
            if (text[0]) return w;
        }
        Sleep( 50 );
    }
    return NULL;
}

static DWORD WINAPI driver( void *arg )
{
    WCHAR t[512], cap[256];
    HWND dlg, box, fs;
    int i, n, pick, maxpos = 0;

    if (!(dlg = find_dialog( L"Format", 15000 ))) { printf( "dialog=none\n" ); fflush( stdout ); return 0; }
    if (!GetDlgItem( dlg, IDC_FMT_FS ))
    {
        /* a message box captioned "Format ...": the system volume's */
        GetDlgItemTextW( dlg, 0xffff, t, 512 );
        for (i = 0; t[i]; i++) if (t[i] == '\n') t[i] = ' ';
        out( "message=%s\n", t );
        PostMessageW( dlg, WM_COMMAND, IDOK, 0 );
        return 0;
    }
    GetWindowTextW( dlg, cap, 256 ); out( "caption=%s\n", cap );
    GetDlgItemTextW( dlg, IDC_FMT_CAPACITY, t, 512 ); out( "capacity=%s\n", t );
    GetDlgItemTextW( dlg, IDC_FMT_LABEL, t, 512 ); out( "label=%s\n", t );
    fs = GetDlgItem( dlg, IDC_FMT_FS );
    GetWindowTextW( fs, t, 512 ); out( "default=%s\n", t );
    n = SendMessageW( fs, CB_GETCOUNT, 0, 0 ); pick = n - 1;
    for (i = 0; i < n; i++)
    {
        SendMessageW( fs, CB_GETLBTEXT, i, (LPARAM)t ); out( "fs=%s\n", t );
        if (!wcscmp( t, L"NTFS" )) pick = i;
    }
    SendMessageW( fs, CB_SETCURSEL, pick, 0 );
    SendMessageW( dlg, WM_COMMAND, MAKEWPARAM( IDC_FMT_FS, CBN_SELCHANGE ), (LPARAM)fs );
    SetDlgItemTextW( dlg, IDC_FMT_LABEL, L"Data" );
    PostMessageW( dlg, WM_COMMAND, IDC_FMT_START, 0 );
    if ((box = find_msgbox( dlg, t, 5000 )))
    {
        for (i = 0; t[i]; i++) if (t[i] == '\n') t[i] = ' ';
        out( "warning=%s\n", t );
        if (GetEnvironmentVariableW( L"FORMAT_PROBE_CANCEL", t, 8 ))
        {
            /* Cancel on the warning: nothing may be formatted */
            PostMessageW( box, WM_COMMAND, IDCANCEL, 0 );
            Sleep( 2500 );
            PostMessageW( dlg, WM_COMMAND, IDCANCEL, 0 );
            return 0;
        }
        PostMessageW( box, WM_COMMAND, IDOK, 0 );
        Sleep( 300 );
    }
    else { printf( "warning=none\n" ); fflush( stdout ); }
    /* the progress while sg-admind works, then "Format Complete." */
    for (i = 0; i < 200; i++)
    {
        int pos = SendDlgItemMessageW( dlg, IDC_FMT_PROGRESS, PBM_GETPOS, 0, 0 );
        if (pos > 0 && !maxpos) maxpos = pos;   /* the first progress shown */
        if ((box = find_msgbox( dlg, t, 50 ))) break;
    }
    printf( "progress=%d\n", maxpos ); fflush( stdout );
    if (box)
    {
        for (i = 0; t[i]; i++) if (t[i] == '\n') t[i] = ' ';
        out( "done=%s\n", t );
        PostMessageW( box, WM_COMMAND, IDOK, 0 );
        Sleep( 300 );
    }
    PostMessageW( dlg, WM_COMMAND, IDCANCEL, 0 );
    return 0;
}

static IContextMenu *drive_menu( WCHAR letter )
{
    WCHAR path[4] = { letter, ':', '\\', 0 };
    IShellFolder *desktop, *parent;
    ITEMIDLIST *pidl;
    LPCITEMIDLIST child;
    IContextMenu *cm = NULL;

    SHGetDesktopFolder( &desktop );
    if (FAILED(IShellFolder_ParseDisplayName( desktop, NULL, NULL, path, NULL, &pidl, NULL ))) return NULL;
    if (SUCCEEDED(SHBindToParent( pidl, &IID_IShellFolder, (void **)&parent, &child )))
    {
        IShellFolder_GetUIObjectOf( parent, NULL, 1, &child, &IID_IContextMenu, NULL, (void **)&cm );
        IShellFolder_Release( parent );
    }
    return cm;
}

int wmain( int argc, WCHAR **argv )
{
    WCHAR letter;
    HANDLE th;

    if (argc < 3) return 2;
    letter = towupper( argv[2][0] );
    main_tid = GetCurrentThreadId();
    CoInitializeEx( NULL, COINIT_APARTMENTTHREADED );
    if (!wcscmp( argv[1], L"format" ))
    {
        th = CreateThread( NULL, 0, driver, NULL, 0, NULL );
        printf( "ret=%#lx\n", SHFormatDrive( NULL, letter - 'A', SHFMT_ID_DEFAULT, 0 ) );
        WaitForSingleObject( th, 5000 );
        return 0;
    }
    if (!wcscmp( argv[1], L"menu" ) || !wcscmp( argv[1], L"invoke" ))
    {
        IContextMenu *cm = drive_menu( letter );
        HMENU menu = CreatePopupMenu();
        int i, n, fmt = -1;
        WCHAR t[256];

        if (!cm) { printf( "nomenu\n" ); return 1; }
        IContextMenu_QueryContextMenu( cm, menu, 0, 1, 0x7fff, CMF_NORMAL );
        n = GetMenuItemCount( menu );
        for (i = 0; i < n; i++)
        {
            MENUITEMINFOW mi = { sizeof(mi), MIIM_STRING | MIIM_ID };
            mi.dwTypeData = t; mi.cch = 256; t[0] = 0;
            GetMenuItemInfoW( menu, i, TRUE, &mi );
            if (!t[0]) continue;
            out( "item=%s\n", t );
            if (!wcscmp( t, L"Form&at..." )) fmt = mi.wID;
        }
        if (!wcscmp( argv[1], L"invoke" ) && fmt > 0)
        {
            CMINVOKECOMMANDINFO ici = { sizeof(ici) };
            ici.lpVerb = MAKEINTRESOURCEA( fmt - 1 );
            ici.nShow = SW_SHOWNORMAL;
            th = CreateThread( NULL, 0, driver, NULL, 0, NULL );
            IContextMenu_InvokeCommand( cm, &ici );
            WaitForSingleObject( th, 5000 );
            printf( "invoked\n" );
        }
        return 0;
    }
    return 2;
}
