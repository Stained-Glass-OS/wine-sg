/* Drives the Create Shortcut wizard (appwiz.cpl,NewLinkHere; patches/sg/8313) for
 * test/newshortcut-gate.sh, and reads a shortcut back.
 *   newshortcut-probe.exe finish TARGET NAME   type TARGET, Next, NAME, Finish
 *   newshortcut-probe.exe missing TARGET       a target that is not there: Next is refused (stays)
 *   newshortcut-probe.exe cancel               Cancel
 *   newshortcut-probe.exe read FILE.lnk        prints "path P" and "args A" */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <prsht.h>
#include <shlobj.h>
#include <stdio.h>

#define IDC_NL_TARGET 1310
#define IDC_NL_NAME   1312

static HWND wizard(void)
{
    int i;
    HWND w;
    for (i = 0; i < 400; i++)
    {
        if ((w = FindWindowW(L"#32770", L"Create Shortcut")) && PropSheet_GetCurrentPageHwnd(w)) return w;
        Sleep(100);
    }
    return NULL;
}

static void settle(void) { Sleep(700); }

int wmain(int argc, WCHAR **argv)
{
    HWND w, page;
    int i;

    if (argc >= 3 && !wcscmp(argv[1], L"read"))
    {
        IShellLinkW *link;
        IPersistFile *pf;
        WCHAR path[MAX_PATH] = L"", args[MAX_PATH] = L"";
        CoInitialize(NULL);
        if (FAILED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&link))) return 3;
        IShellLinkW_QueryInterface(link, &IID_IPersistFile, (void **)&pf);
        if (FAILED(IPersistFile_Load(pf, argv[2], STGM_READ))) { printf("unreadable\n"); return 4; }
        IShellLinkW_GetPath(link, path, MAX_PATH, NULL, SLGP_RAWPATH);
        IShellLinkW_GetArguments(link, args, MAX_PATH);
        printf("path %ls\nargs %ls\n", path, args);
        return 0;
    }
    if (!(w = wizard()))
    {
        WCHAR t[128], c[64];
        printf("no wizard\n");
        for (w = GetWindow(GetDesktopWindow(), GW_CHILD); w; w = GetWindow(w, GW_HWNDNEXT))
        {
            GetWindowTextW(w, t, 128); GetClassNameW(w, c, 64);
            if (t[0]) printf("window '%ls' class %ls visible %d\n", t, c, IsWindowVisible(w));
        }
        return 2;
    }
    page = PropSheet_GetCurrentPageHwnd(w);
    if (!wcscmp(argv[1], L"cancel"))
    {
        PropSheet_PressButton(w, PSBTN_CANCEL);
    }
    else if (argc >= 3 && !wcscmp(argv[1], L"missing"))
    {
        HWND box;
        SetDlgItemTextW(page, IDC_NL_TARGET, argv[2]);
        PostMessageW(w, PSM_PRESSBUTTON, PSBTN_NEXT, 0);
        for (i = 0, box = NULL; i < 50 && !box; i++)
        {
            Sleep(100);
            for (box = GetWindow(GetDesktopWindow(), GW_CHILD); box; box = GetWindow(box, GW_HWNDNEXT))
            {
                WCHAR cls[16];
                if (box != w && GetWindow(box, GW_OWNER) == w && GetClassNameW(box, cls, 16) && !wcscmp(cls, L"#32770")) break;
            }
        }
        printf("message %s\n", box ? "shown" : "none");
        if (box) PostMessageW(box, WM_COMMAND, IDOK, 0);
        settle();
        printf("page %s\n", GetDlgItem(PropSheet_GetCurrentPageHwnd(w), IDC_NL_TARGET) ? "target" : "other");
        PropSheet_PressButton(w, PSBTN_CANCEL);
    }
    else if (argc >= 4 && !wcscmp(argv[1], L"finish"))
    {
        SetDlgItemTextW(page, IDC_NL_TARGET, argv[2]);
        PropSheet_PressButton(w, PSBTN_NEXT);
        settle();
        page = PropSheet_GetCurrentPageHwnd(w);
        {
            WCHAR suggested[MAX_PATH] = L"";
            GetDlgItemTextW(page, IDC_NL_NAME, suggested, MAX_PATH);
            printf("suggested %ls\n", suggested);
        }
        if (wcscmp(argv[3], L"-")) SetDlgItemTextW(page, IDC_NL_NAME, argv[3]);
        PropSheet_PressButton(w, PSBTN_FINISH);
    }
    for (i = 0; i < 100 && IsWindow(w); i++) Sleep(100);
    printf("closed %s\n", IsWindow(w) ? "no" : "yes");
    return 0;
}
