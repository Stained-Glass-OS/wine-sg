/* test/expcmd-gate.sh (patches/sg/8338): a file's context menu with registry verbs that name an
 * ExplorerCommandHandler (test/expcmd-handler.c, registered by the gate for the user). Prints the
 * menu's items, then invokes "Probe command ..." and prints what the handler wrote. */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdio.h>

static void list_menu(HMENU menu, int depth)
{
    int i, n = GetMenuItemCount(menu);
    for (i = 0; i < n; i++)
    {
        WCHAR text[256] = L"";
        MENUITEMINFOW mi = { sizeof(mi), MIIM_STRING | MIIM_ID | MIIM_SUBMENU | MIIM_FTYPE | MIIM_STATE };
        mi.dwTypeData = text;
        mi.cch = 256;
        if (!GetMenuItemInfoW(menu, i, TRUE, &mi) || (mi.fType & MFT_SEPARATOR)) continue;
        printf("item: %*s%ls (id %u%s)\n", depth * 2, "", text, mi.wID, (mi.fState & MFS_DISABLED) ? " disabled" : "");
        if (mi.hSubMenu) list_menu(mi.hSubMenu, depth + 1);
    }
}

static UINT find_item(HMENU menu, const WCHAR *prefix)
{
    int i, n = GetMenuItemCount(menu);
    for (i = 0; i < n; i++)
    {
        WCHAR text[256] = L"";
        MENUITEMINFOW mi = { sizeof(mi), MIIM_STRING | MIIM_ID };
        mi.dwTypeData = text;
        mi.cch = 256;
        if (GetMenuItemInfoW(menu, i, TRUE, &mi) && !wcsncmp(text, prefix, lstrlenW(prefix))) return mi.wID;
    }
    return 0;
}

int main(void)
{
    WCHAR file[MAX_PATH], out[MAX_PATH];
    IShellFolder *desktop, *parent;
    PCUITEMID_CHILD child;
    ITEMIDLIST *pidl;
    IContextMenu *cm;
    HMENU menu;
    HANDLE h;
    UINT id;
    char buf[512] = "";
    FILE *f;

    CoInitialize(NULL);
    GetTempPathW(MAX_PATH, file);
    lstrcatW(file, L"expcmd-item.txt");
    h = CreateFileW(file, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    CloseHandle(h);
    GetTempPathW(MAX_PATH, out);
    lstrcatW(out, L"expcmd-invoked.txt");
    DeleteFileW(out);

    SHGetDesktopFolder(&desktop);
    if (FAILED(IShellFolder_ParseDisplayName(desktop, NULL, NULL, file, NULL, &pidl, NULL))) { printf("no pidl\n"); return 1; }
    if (FAILED(SHBindToParent(pidl, &IID_IShellFolder, (void **)&parent, &child))) { printf("no parent\n"); return 1; }
    if (FAILED(IShellFolder_GetUIObjectOf(parent, NULL, 1, &child, &IID_IContextMenu, NULL, (void **)&cm)))
    { printf("no menu\n"); return 1; }
    menu = CreatePopupMenu();
    IContextMenu_QueryContextMenu(cm, menu, 0, 1, 0x7fff, CMF_NORMAL);
    list_menu(menu, 0);
    if ((id = find_item(menu, L"Probe command")))
    {
        CMINVOKECOMMANDINFO info = { sizeof(info) };
        info.lpVerb = MAKEINTRESOURCEA(id - 1);
        info.nShow = SW_SHOWNORMAL;
        printf("invoke: %#lx\n", IContextMenu_InvokeCommand(cm, &info));
        if ((f = _wfopen(out, L"r")))
        {
            if (fgets(buf, sizeof(buf), f)) printf("invoked: %s", buf);
            fclose(f);
        }
    }
    IContextMenu_Release(cm);
    DestroyMenu(menu);
    DeleteFileW(file);
    DeleteFileW(out);
    return 0;
}
