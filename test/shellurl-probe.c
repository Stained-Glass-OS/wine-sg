#include <windows.h>
#include <shlobj.h>
#include <stdio.h>
int wmain(int argc, WCHAR **argv)
{
    int i;
    CoInitialize(NULL);
    for (i = 1; i < argc; i++)
    {
        ITEMIDLIST *pidl = NULL; WCHAR path[MAX_PATH] = L"?"; SFGAOF a = SFGAO_FOLDER;
        HRESULT hr = SHParseDisplayName(argv[i], NULL, &pidl, SFGAO_FOLDER, &a);
        WCHAR *name = NULL;
        if (pidl) { SHGetPathFromIDListW(pidl, path); SHGetNameFromIDList(pidl, SIGDN_DESKTOPABSOLUTEPARSING, &name); }
        printf("%ls -> hr=%08lx folder=%d size=%u path=%ls parse=%ls\n", argv[i], hr, !!(a & SFGAO_FOLDER), pidl ? ILGetSize(pidl) : 0, path, name ? name : L"-");
    }
    return 0;
}
