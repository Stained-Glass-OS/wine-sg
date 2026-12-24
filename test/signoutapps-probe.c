/* signoutapps-probe.c (patches/sg/8984, 5931; gate signoutapps-gate.sh): programs as signing out meets them.
 *   signoutapps-probe leaver           several windows; ends itself at the first WM_ENDSESSION, the others' answers owed
 *   signoutapps-probe answers TITLE    a visible window that lets the session end
 *   signoutapps-probe refuses TITLE    a visible window that thinks for a second, then refuses (WM_QUERYENDSESSION: FALSE)
 *   signoutapps-probe type TEXT [N]    TEXT typed into the Nth Notepad window (unsaved)
 *   signoutapps-probe notepads         every Notepad window's tabs: "modified=M text=T"
 *   signoutapps-probe asked            WM_QUERYENDSESSION then WM_ENDSESSION(FALSE) to a Notepad: a sign-out cancelled
 *   signoutapps-probe dialog MS OK|CANCEL|LOOK  wineboot's "Waiting for Program" within MS: prints its text, presses the button
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

#define SGN_TABCOUNT   (WM_APP + 0x51)
#define SGN_GETEDITOR  (WM_APP + 0x53)
#define SGN_ISMODIFIED (WM_APP + 0x54)

static int mode;   /* 0 leaver, 1 answers, 2 refuses */
static HWND main_window;

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg)
    {
    case WM_QUERYENDSESSION:
        if (mode == 2 && hwnd == main_window) { Sleep(1000); return FALSE; }
        return TRUE;
    case WM_ENDSESSION:
        if (hwnd == main_window) { printf("ENDSESSION %d\n", (int)wp); fflush(stdout); }
        if (!mode && wp) TerminateProcess(GetCurrentProcess(), 0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static int run(const WCHAR *title, int hidden)
{
    WNDCLASSW wc = {0};
    MSG msg;
    int i;
    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"SgSignOutGate";
    RegisterClassW(&wc);
    main_window = CreateWindowExW(0, L"SgSignOutGate", title, WS_OVERLAPPEDWINDOW | WS_VISIBLE, 50, 50, 300, 200, NULL, NULL, wc.hInstance, NULL);
    for (i = 0; i < hidden; i++) CreateWindowExW(0, L"SgSignOutGate", L"", WS_POPUP, 0, 0, 10, 10, NULL, NULL, wc.hInstance, NULL);
    printf("READY %lu\n", GetCurrentProcessId());
    fflush(stdout);
    while (GetMessageW(&msg, NULL, 0, 0) > 0) DispatchMessageW(&msg);
    return 0;
}

static HWND notepads[16];
static int count;

static BOOL CALLBACK find_proc(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    GetClassNameW(hwnd, cls, 64);
    if (!lstrcmpW(cls, L"Notepad") && IsWindowVisible(hwnd) && count < 16) notepads[count++] = hwnd;
    return TRUE;
}

int wmain(int argc, WCHAR **argv)
{
    int i, k, n;
    if (argc < 2) return 2;
    if (!lstrcmpW(argv[1], L"leaver")) return run(L"Leaver", 4);
    if (!lstrcmpW(argv[1], L"answers") && argc > 2) { mode = 1; return run(argv[2], 0); }
    if (!lstrcmpW(argv[1], L"refuses") && argc > 2) { mode = 2; return run(argv[2], 0); }
    if (!lstrcmpW(argv[1], L"type") && argc > 2)
    {
        int want = argc > 3 ? _wtoi(argv[3]) : 1;
        HWND ed;
        for (i = 0; i < 60 && count < want; i++) { count = 0; EnumWindows(find_proc, 0); if (count < want) Sleep(500); }
        /* the newest window first in Z order: the one with nothing typed yet */
        for (i = 0; i < count; i++)
        {
            if (SendMessageW(notepads[i], SGN_ISMODIFIED, -1, 0)) continue;
            ed = (HWND)SendMessageW(notepads[i], SGN_GETEDITOR, -1, 0);
            for (k = 0; argv[2][k]; k++) SendMessageW(ed, WM_CHAR, argv[2][k], 1);
            printf("typed=%d\n", (int)SendMessageW(notepads[i], SGN_ISMODIFIED, -1, 0));
            return 0;
        }
        printf("no notepad (%d windows)\n", count);
        return 1;
    }
    if (!lstrcmpW(argv[1], L"notepads"))
    {
        EnumWindows(find_proc, 0);
        for (i = 0; i < count; i++)
            for (k = 0, n = SendMessageW(notepads[i], SGN_TABCOUNT, 0, 0); k < n; k++)
            {
                WCHAR text[256] = L"";
                SendMessageW((HWND)SendMessageW(notepads[i], SGN_GETEDITOR, k, 0), WM_GETTEXT, 256, (LPARAM)text);
                printf("modified=%d text=%ls\n", (int)SendMessageW(notepads[i], SGN_ISMODIFIED, k, 0), text);
            }
        printf("windows=%d\n", count);
        return 0;
    }
    if (!lstrcmpW(argv[1], L"asked"))
    {
        EnumWindows(find_proc, 0);
        if (!count) { printf("no notepad\n"); return 1; }
        printf("answer=%d\n", (int)SendMessageW(notepads[0], WM_QUERYENDSESSION, 0, 0));
        SendMessageW(notepads[0], WM_ENDSESSION, FALSE, 0);
        return 0;
    }
    if (!lstrcmpW(argv[1], L"dialog") && argc > 3)
    {
        WCHAR text[512] = L"";
        HWND dlg = NULL;
        int id = !lstrcmpW(argv[3], L"OK") ? IDOK : IDCANCEL;
        for (i = 0; i < _wtoi(argv[2]) / 200 && !dlg; i++) { dlg = FindWindowW(NULL, L"Waiting for Program"); if (!dlg) Sleep(200); }
        if (!dlg) { printf("dialog=none\n"); return 1; }
        GetDlgItemTextW(dlg, 3, text, ARRAYSIZE(text));
        printf("dialog=%ls\n", text);
        fflush(stdout);
        if (lstrcmpW(argv[3], L"LOOK")) PostMessageW(dlg, WM_COMMAND, MAKEWPARAM(id, BN_CLICKED), (LPARAM)GetDlgItem(dlg, id));
        return 0;
    }
    return 2;
}
