/* A drive's Rename (patches/sg/8314; ledger i1317), run by test/drivelabel-gate.sh.
 *   drivelabel-probe.exe attrs X      can-rename=0|1 for drive X: in This PC
 *   drivelabel-probe.exe menu X       rename=enabled|disabled|none: the drive's menu's Rename
 *   drivelabel-probe.exe set X NAME   This PC's SetNameOf: hr=0x..., then any message box's text
 *                                     (closed by the probe) as message=... */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

static IShellFolder *mycomp;

static ITEMIDLIST *drive_pidl(WCHAR letter)
{
    WCHAR root[4] = { letter, ':', '\\', 0 };
    ITEMIDLIST *pidl = NULL;
    IShellFolder_ParseDisplayName(mycomp, NULL, NULL, root, NULL, &pidl, NULL);
    return pidl;
}

static DWORD WINAPI close_boxes(void *arg)
{
    int i;
    for (i = 0; i < 300; i++)
    {
        HWND box = FindWindowW(L"#32770", L"Rename Drive");
        if (box)
        {
            WCHAR text[1024] = L"";
            HWND child = FindWindowExW(box, NULL, L"Static", NULL);
            while (child && !text[0])
            {
                GetWindowTextW(child, text, ARRAYSIZE(text));
                if (!text[0]) child = FindWindowExW(box, child, L"Static", NULL);
            }
            for (WCHAR *p = text; *p; p++) if (*p == '\n' || *p == '\r') *p = ' ';
            printf("message=%ls\n", text);
            fflush(stdout);
            PostMessageW(box, WM_COMMAND, IDOK, 0);
            return 0;
        }
        Sleep(100);
    }
    return 0;
}

int wmain(int argc, WCHAR **argv)
{
    IShellFolder *desktop;
    ITEMIDLIST *mc, *pidl;

    if (argc < 3) return 2;
    CoInitialize(NULL);
    SHGetDesktopFolder(&desktop);
    SHGetSpecialFolderLocation(NULL, CSIDL_DRIVES, &mc);
    IShellFolder_BindToObject(desktop, mc, NULL, &IID_IShellFolder, (void **)&mycomp);
    if (!mycomp || !(pidl = drive_pidl(argv[2][0]))) { printf("no drive\n"); return 3; }

    if (!wcscmp(argv[1], L"attrs"))
    {
        SFGAOF attr = SFGAO_CANRENAME;
        IShellFolder_GetAttributesOf(mycomp, 1, (LPCITEMIDLIST *)&pidl, &attr);
        printf("can-rename=%d\n", (attr & SFGAO_CANRENAME) ? 1 : 0);
    }
    else if (!wcscmp(argv[1], L"menu"))
    {
        IContextMenu *cm;
        HMENU menu = CreatePopupMenu();
        int i, n;
        const char *state = "none";
        if (FAILED(IShellFolder_GetUIObjectOf(mycomp, NULL, 1, (LPCITEMIDLIST *)&pidl, &IID_IContextMenu, NULL, (void **)&cm)))
            return 4;
        IContextMenu_QueryContextMenu(cm, menu, 0, 1, 0x7fff, CMF_NORMAL | CMF_CANRENAME | CMF_EXPLORE);   /* as File Explorer asks */
        n = GetMenuItemCount(menu);
        for (i = 0; i < n; i++)
        {
            WCHAR text[128];
            GetMenuStringW(menu, i, text, ARRAYSIZE(text), MF_BYPOSITION);
            if (!wcscmp(text, L"Rename") || !wcscmp(text, L"Re&name") || !wcscmp(text, L"Rena&me") || !wcscmp(text, L"&Rename"))
                state = (GetMenuState(menu, i, MF_BYPOSITION) & (MF_GRAYED | MF_DISABLED)) ? "disabled" : "enabled";
        }
        printf("rename=%s\n", state);
    }
    else if (!wcscmp(argv[1], L"set") && argc > 3)
    {
        ITEMIDLIST *out = NULL;
        HANDLE t = CreateThread(NULL, 0, close_boxes, NULL, 0, NULL);
        HRESULT hr = IShellFolder_SetNameOf(mycomp, NULL, pidl, argv[3], SHGDN_INFOLDER, &out);
        printf("hr=%#lx out=%d\n", hr, out != NULL);
        fflush(stdout);
        WaitForSingleObject(t, SUCCEEDED(hr) ? 0 : 5000);
    }
    return 0;
}
