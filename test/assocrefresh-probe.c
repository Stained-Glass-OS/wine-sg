/* For test/assocrefresh-gate.sh:
 *   rect       File Explorer's window (ExplorerWClass): "left top right bottom"
 *   register   .zzgate is Gate.Doc (its default and OpenWithProgids, as an installer or
 *              Settings > Default apps registers it), whose icon is Notepad's; then SHChangeNotify(SHCNE_ASSOCCHANGED), as an
 *              installer does -- from this process, not File Explorer's
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>
#include <string.h>
int main( int argc, char **argv )
{
    if (argc < 2) return 2;
    if (!strcmp( argv[1], "rect" ))
    {
        HWND hwnd = FindWindowW( L"ExplorerWClass", NULL );
        RECT r;
        if (!hwnd || !GetWindowRect( hwnd, &r )) { printf( "none\n" ); return 1; }
        printf( "%ld %ld %ld %ld\n", r.left, r.top, r.right, r.bottom );
        return 0;
    }
    if (!strcmp( argv[1], "register" ))
    {
        static const WCHAR icon[] = L"C:\\windows\\system32\\notepad.exe,0";
        RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Classes\\Gate.Doc", NULL, REG_SZ, L"Gate document", 28 );
        RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Classes\\Gate.Doc\\DefaultIcon", NULL, REG_SZ, icon, sizeof(icon) );
        RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Classes\\Gate.Doc\\shell\\open\\command", NULL, REG_SZ,
                         L"notepad.exe \"%1\"", 36 );
        RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Classes\\.zzgate", NULL, REG_SZ, L"Gate.Doc", 18 );
        RegSetKeyValueW( HKEY_CURRENT_USER, L"Software\\Classes\\.zzgate\\OpenWithProgids", L"Gate.Doc", REG_NONE, NULL, 0 );
        SHChangeNotify( SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL );
        Sleep( 500 );
        printf( "registered\n" );
        return 0;
    }
    return 2;
}
