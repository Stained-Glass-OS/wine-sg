/* viewnested-probe <dest> <src>: a folder view (the Explorer Browser control, as File Explorer
 * shows a folder) open on <dest>; then <src> -- a folder with files in subfolders -- is copied
 * into <dest> with SHFileOperation, and the view's rows are printed once its change notices
 * have arrived: "row NAME" for each, "rows N". Only <dest>'s own items are rows.
 * viewnested-probe <dest> /notify <path>...: the notices alone, as a long copy sends them
 * while the folder itself no longer changes (SHCNE_CREATE for each <path>, SHCNE_MKDIR for a
 * path ending in a backslash). */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <commctrl.h>
#include <stdio.h>

static HWND find_list(HWND parent)
{
    HWND c = NULL, found;
    while ((c = FindWindowExW(parent, c, NULL, NULL)))
    {
        WCHAR cls[64];
        GetClassNameW(c, cls, 64);
        if (!lstrcmpiW(cls, L"SysListView32")) return c;
        if ((found = find_list(c))) return found;
    }
    return NULL;
}

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((LONG)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        Sleep(20);
    }
}

int wmain(int argc, WCHAR **argv)
{
    IExplorerBrowser *eb;
    FOLDERSETTINGS fs = { FVM_DETAILS, 0 };
    RECT rc = { 0, 0, 600, 400 };
    PIDLIST_ABSOLUTE pidl;
    SHFILEOPSTRUCTW op = {0};
    WCHAR from[MAX_PATH + 2] = {0}, to[MAX_PATH + 2] = {0}, name[MAX_PATH];
    HWND host, list;
    int i, n;

    if (argc < 3) return 2;
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    host = CreateWindowExW(0, L"STATIC", L"viewnested", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 640, 480, NULL, NULL, NULL, NULL);
    if (FAILED(CoCreateInstance(&CLSID_ExplorerBrowser, NULL, CLSCTX_INPROC_SERVER, &IID_IExplorerBrowser, (void **)&eb)))
    { printf("no ExplorerBrowser\n"); return 3; }
    if (FAILED(IExplorerBrowser_Initialize(eb, host, &rc, &fs))) { printf("no Initialize\n"); return 3; }
    if (FAILED(SHParseDisplayName(argv[1], NULL, &pidl, 0, NULL))) { printf("no pidl\n"); return 3; }
    if (FAILED(IExplorerBrowser_BrowseToIDList(eb, pidl, 0))) { printf("no browse\n"); return 3; }
    pump(1500);
    if (!(list = find_list(host))) { printf("no list\n"); return 4; }
    printf("rows-before %d\n", (int)SendMessageW(list, LVM_GETITEMCOUNT, 0, 0));
    if (!lstrcmpW(argv[2], L"/notify"))
    {
        for (i = 3; i < argc; i++)
        {
            WCHAR p[MAX_PATH];
            int len;
            lstrcpynW(p, argv[i], MAX_PATH);
            len = lstrlenW(p);
            if (len && p[len - 1] == '\\') { p[len - 1] = 0; SHChangeNotify(SHCNE_MKDIR, SHCNF_PATHW, p, NULL); }
            else SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW, p, NULL);
        }
        goto rows;
    }
    lstrcpynW(from, argv[2], MAX_PATH);
    lstrcpynW(to, argv[1], MAX_PATH);
    op.hwnd = host;
    op.wFunc = FO_COPY;
    op.pFrom = from;
    op.pTo = to;
    op.fFlags = FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI;
    printf("copy %d\n", SHFileOperationW(&op));
rows:
    pump(3000);
    n = (int)SendMessageW(list, LVM_GETITEMCOUNT, 0, 0);
    for (i = 0; i < n; i++)
    {
        LVITEMW it = { 0 };
        it.pszText = name; it.cchTextMax = MAX_PATH; name[0] = 0;
        SendMessageW(list, LVM_GETITEMTEXTW, i, (LPARAM)&it);
        printf("row %ls\n", name);
    }
    printf("rows %d\n", n);
    fflush(stdout);
    IExplorerBrowser_Destroy(eb);
    return 0;
}
