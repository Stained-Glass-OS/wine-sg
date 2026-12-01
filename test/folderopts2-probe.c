/* folderopts2-probe: the rest of File Explorer Options' View and Search tabs
 * reaching the shell (patches/sg/8624, 8625), for test/folderopts2-gate.sh.
 *
 *   folderopts2-probe drives              This PC's drives as the shell names them: drive=<name>
 *   folderopts2-probe merge SRC DSTDIR    SHFileOperation copies folder SRC into DSTDIR (which
 *                                         has a folder of its name): asked=0|1 (a confirmation
 *                                         window came up -- it is answered Yes)
 *   folderopts2-probe infotip DIR NAME    a program's own file view (ExplorerBrowser) on DIR:
 *                                         NAME's pop-up description, tip=<text with | for lines>
 *   folderopts2-probe checks DIR NAME     the view's check boxes: checkboxes=0|1, and ticking
 *                                         NAME's box selects it: selected=0|1
 *   folderopts2-probe search TITLE TEXT   File Explorer's window TITLE searches for TEXT
 *   folderopts2-probe type TITLE CHAR     a character typed into File Explorer's file list
 *   folderopts2-probe searchbox TITLE     searchbox=<the search box's text>
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <shlwapi.h>
#include <stdio.h>

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        Sleep(20);
    }
}

static int drives(void)
{
    IShellFolder *desktop, *pc;
    ITEMIDLIST *mycomputer, *child;
    IEnumIDList *ids;
    STRRET name;
    WCHAR buf[MAX_PATH];

    CoInitialize(NULL);
    SHGetDesktopFolder(&desktop);
    SHGetSpecialFolderLocation(NULL, CSIDL_DRIVES, &mycomputer);
    if (FAILED(IShellFolder_BindToObject(desktop, mycomputer, NULL, &IID_IShellFolder, (void **)&pc))) return 1;
    if (IShellFolder_EnumObjects(pc, NULL, SHCONTF_FOLDERS, &ids) != S_OK) return 1;
    while (IEnumIDList_Next(ids, 1, &child, NULL) == S_OK)
    {
        if (SUCCEEDED(IShellFolder_GetDisplayNameOf(pc, child, SHGDN_NORMAL, &name)) &&
            SUCCEEDED(StrRetToBufW(&name, child, buf, MAX_PATH)))
            wprintf(L"drive=%ls\n", buf);
        CoTaskMemFree(child);
    }
    return 0;
}

static WCHAR merge_src[MAX_PATH + 2], merge_dst[MAX_PATH + 2];
static DWORD WINAPI merge_thread(void *arg)
{
    SHFILEOPSTRUCTW op = { 0 };
    op.wFunc = FO_COPY;
    op.pFrom = merge_src;
    op.pTo = merge_dst;
    op.fFlags = FOF_NOCONFIRMMKDIR | FOF_SILENT;
    return SHFileOperationW(&op);
}

static BOOL CALLBACK find_dialog(HWND hwnd, LPARAM lp)
{
    WCHAR cls[16];
    DWORD pid;
    GetWindowThreadProcessId(hwnd, &pid);
    GetClassNameW(hwnd, cls, 16);
    if (pid == GetCurrentProcessId() && !lstrcmpW(cls, L"#32770") && IsWindowVisible(hwnd)) { *(HWND *)lp = hwnd; return FALSE; }
    return TRUE;
}

static int merge(const WCHAR *src, const WCHAR *dst)
{
    HANDLE thread;
    HWND dlg = NULL;
    int i;
    lstrcpynW(merge_src, src, MAX_PATH);
    merge_src[lstrlenW(merge_src) + 1] = 0;
    lstrcpynW(merge_dst, dst, MAX_PATH);
    merge_dst[lstrlenW(merge_dst) + 1] = 0;
    thread = CreateThread(NULL, 0, merge_thread, NULL, 0, NULL);
    for (i = 0; i < 40 && !dlg && WaitForSingleObject(thread, 100) == WAIT_TIMEOUT; i++) EnumWindows(find_dialog, (LPARAM)&dlg);
    if (dlg)
    {
        HWND yes = GetDlgItem(dlg, IDYES);
        if (!yes) yes = GetDlgItem(dlg, IDOK);
        if (yes) PostMessageW(yes, BM_CLICK, 0, 0); else PostMessageW(dlg, WM_COMMAND, IDYES, 0);
    }
    WaitForSingleObject(thread, 10000);
    printf("asked=%d\n", dlg != NULL);
    return 0;
}

/* ---- a program's own file view ------------------------------------------------------ */
static LRESULT CALLBACK host_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) { return DefWindowProcW(hwnd, msg, wp, lp); }

static BOOL CALLBACK find_list(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    GetClassNameW(hwnd, cls, 64);
    if (!lstrcmpW(cls, L"SysListView32") && IsWindowVisible(hwnd)) { *(HWND *)lp = hwnd; return FALSE; }
    return TRUE;
}

static HWND host_view(const WCHAR *dir, IExplorerBrowser **out)
{
    WNDCLASSW wc = { 0 };
    FOLDERSETTINGS fs = { FVM_DETAILS, 0 };
    RECT rc = { 0, 0, 600, 400 };
    ITEMIDLIST *pidl;
    HWND host, list = NULL;

    CoInitialize(NULL);
    wc.lpfnWndProc = host_proc; wc.lpszClassName = L"folderopts2-host"; wc.hInstance = GetModuleHandleW(NULL);
    RegisterClassW(&wc);
    host = CreateWindowW(L"folderopts2-host", L"folderopts2 host", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 640, 480,
                         NULL, NULL, NULL, NULL);
    if (FAILED(CoCreateInstance(&CLSID_ExplorerBrowser, NULL, CLSCTX_INPROC_SERVER, &IID_IExplorerBrowser, (void **)out)))
        return NULL;
    IExplorerBrowser_Initialize(*out, host, &rc, &fs);
    pidl = ILCreateFromPathW(dir);
    IExplorerBrowser_BrowseToIDList(*out, pidl, SBSP_ABSOLUTE);
    ILFree(pidl);
    pump(1500);
    EnumChildWindows(host, find_list, (LPARAM)&list);
    return list;
}

static int find_item(HWND list, const WCHAR *name)
{
    LVFINDINFOW fi = { LVFI_STRING };
    fi.psz = name;
    return (int)SendMessageW(list, LVM_FINDITEMW, -1, (LPARAM)&fi);
}

static int infotip(const WCHAR *dir, const WCHAR *name)
{
    IExplorerBrowser *eb;
    HWND list = host_view(dir, &eb);
    NMLVGETINFOTIPW tip = { { 0 } };
    WCHAR text[1024] = L"", *p;
    if (!list) { printf("no list view\n"); return 1; }
    tip.hdr.hwndFrom = list;
    tip.hdr.idFrom = GetDlgCtrlID(list);
    tip.hdr.code = LVN_GETINFOTIPW;
    tip.pszText = text;
    tip.cchTextMax = ARRAYSIZE(text);
    tip.iItem = find_item(list, name);
    if (tip.iItem < 0) { wprintf(L"no item %ls\n", name); return 1; }
    printf("infotip-style=%d\n", (SendMessageW(list, LVM_GETEXTENDEDLISTVIEWSTYLE, 0, 0) & LVS_EX_INFOTIP) ? 1 : 0);
    SendMessageW(GetParent(list), WM_NOTIFY, tip.hdr.idFrom, (LPARAM)&tip);
    for (p = text; *p; p++) if (*p == '\n') *p = '|';
    wprintf(L"tip=%ls\n", text);
    return 0;
}

static int checks(const WCHAR *dir, const WCHAR *name)
{
    IExplorerBrowser *eb;
    HWND list = host_view(dir, &eb);
    LVITEMW st = { 0 };
    int i;
    if (!list) { printf("no list view\n"); return 1; }
    printf("checkboxes=%d\n", (SendMessageW(list, LVM_GETEXTENDEDLISTVIEWSTYLE, 0, 0) & LVS_EX_CHECKBOXES) ? 1 : 0);
    if ((i = find_item(list, name)) < 0) { wprintf(L"no item %ls\n", name); return 1; }
    st.stateMask = LVIS_STATEIMAGEMASK;
    st.state = INDEXTOSTATEIMAGEMASK(2);
    SendMessageW(list, LVM_SETITEMSTATE, i, (LPARAM)&st);
    pump(300);
    printf("selected=%d\n", (SendMessageW(list, LVM_GETITEMSTATE, i, LVIS_SELECTED) & LVIS_SELECTED) ? 1 : 0);
    return 0;
}

/* ---- File Explorer's window ------------------------------------------------------------ */
struct finder { const WCHAR *title; HWND found; };
static BOOL CALLBACK find_explorer(HWND hwnd, LPARAM lp)
{
    struct finder *f = (struct finder *)lp;
    WCHAR cls[64], title[MAX_PATH];
    GetClassNameW(hwnd, cls, 64);
    GetWindowTextW(hwnd, title, MAX_PATH);
    if (!lstrcmpW(cls, L"ExplorerWClass") && !lstrcmpW(title, f->title)) { f->found = hwnd; return FALSE; }
    return TRUE;
}

static HWND explorer(const WCHAR *title)
{
    struct finder f = { title, NULL };
    int i;
    for (i = 0; i < 100 && !f.found; i++) { EnumWindows(find_explorer, (LPARAM)&f); if (!f.found) Sleep(200); }
    return f.found;
}

struct edits { HWND found[4]; int n; };
static BOOL CALLBACK find_edits(HWND hwnd, LPARAM lp)
{
    struct edits *e = (struct edits *)lp;
    WCHAR cls[16];
    GetClassNameW(hwnd, cls, 16);
    if (!lstrcmpiW(cls, L"Edit") && e->n < 4 && GetDlgCtrlID(hwnd) == 2) e->found[e->n++] = hwnd;
    return TRUE;
}

static HWND search_box(HWND w)
{
    struct edits e = { { 0 }, 0 };
    EnumChildWindows(w, find_edits, (LPARAM)&e);
    return e.n ? e.found[0] : NULL;
}

int wmain(int argc, WCHAR **argv)
{
    HWND w, box, list = NULL;
    if (argc >= 2 && !lstrcmpW(argv[1], L"drives")) return drives();
    if (argc >= 4 && !lstrcmpW(argv[1], L"merge")) return merge(argv[2], argv[3]);
    if (argc >= 4 && !lstrcmpW(argv[1], L"infotip")) return infotip(argv[2], argv[3]);
    if (argc >= 4 && !lstrcmpW(argv[1], L"checks")) return checks(argv[2], argv[3]);
    if (argc >= 3 && (w = explorer(argv[2])) == NULL) { wprintf(L"no window %ls\n", argv[2]); return 1; }
    if (argc >= 4 && !lstrcmpW(argv[1], L"search"))
    {
        if (!(box = search_box(w))) { printf("no search box\n"); return 1; }
        SendMessageW(box, WM_SETTEXT, 0, (LPARAM)argv[3]);
        PostMessageW(box, WM_KEYDOWN, VK_RETURN, 1);
        printf("searching\n");
        return 0;
    }
    if (argc >= 4 && !lstrcmpW(argv[1], L"type"))
    {
        EnumChildWindows(w, find_list, (LPARAM)&list);
        if (!list) { printf("no list view\n"); return 1; }
        SetForegroundWindow(w);
        PostMessageW(list, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(5, 200));
        PostMessageW(list, WM_LBUTTONUP, 0, MAKELPARAM(5, 200));
        Sleep(500);
        PostMessageW(list, WM_CHAR, argv[3][0], 1);
        printf("typed\n");
        return 0;
    }
    if (argc >= 3 && !lstrcmpW(argv[1], L"searchbox"))
    {
        WCHAR t[256] = L"";
        /* WM_GETTEXT: GetWindowText of another process's edit control gives the text it was
         * created or set with, not what was typed into it (as on Windows) */
        if ((box = search_box(w))) SendMessageTimeoutW(box, WM_GETTEXT, 256, (LPARAM)t, SMTO_ABORTIFHUNG, 5000, NULL);
        wprintf(L"searchbox=%ls\n", t);
        return 0;
    }
    printf("usage\n");
    return 2;
}
