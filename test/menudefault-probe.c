/* A file's shell menu: which item is the default (bold) one (patches/sg/8320), run by
 * test/menudefault-gate.sh: menudefault-probe PATH prints "default=<text>" (empty for none). */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

int wmain(int argc, WCHAR **argv)
{
    IShellFolder *desk, *parent;
    ITEMIDLIST *pidl;
    const ITEMIDLIST *child;
    IContextMenu *cm;
    HMENU menu = CreatePopupMenu();
    WCHAR text[128] = L"";
    UINT id;
    char buf[256];

    if (argc < 2) return 2;
    CoInitialize(NULL);
    SHGetDesktopFolder(&desk);
    if (FAILED(IShellFolder_ParseDisplayName(desk, NULL, NULL, argv[1], NULL, &pidl, NULL))) return 3;
    if (FAILED(SHBindToParent(pidl, &IID_IShellFolder, (void **)&parent, &child))) return 4;
    if (FAILED(IShellFolder_GetUIObjectOf(parent, NULL, 1, &child, &IID_IContextMenu, NULL, (void **)&cm))) return 5;
    IContextMenu_QueryContextMenu(cm, menu, 0, 1, 0x7fff, CMF_NORMAL | CMF_EXPLORE | CMF_CANRENAME);
    if ((id = GetMenuDefaultItem(menu, FALSE, 0)) != (UINT)-1) GetMenuStringW(menu, id, text, ARRAYSIZE(text), MF_BYCOMMAND);
    WideCharToMultiByte(CP_UTF8, 0, text, -1, buf, sizeof(buf), NULL, NULL);
    printf("default=%s\n", buf);
    return 0;
}
