/* The list view's info tip (patches/sg/8316, 8319), run by test/infotip-gate.sh: the tip shown on
 * hovering lets the mouse through (HTTRANSPARENT), and a right click (the context menu), a left
 * click, a key or scrolling ends it -- it stayed over the menu and covered its items -- and it shows
 * only while the list's window is active. */
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>

#ifndef ARRAY_SIZE
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))
#endif

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok) failures++;
}

static LRESULT CALLBACK parent_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_NOTIFY && ((NMHDR *)lp)->code == LVN_GETINFOTIPW)
    {
        NMLVGETINFOTIPW *tip = (NMLVGETINFOTIPW *)lp;
        lstrcpynW(tip->pszText, L"Type: Text Document", tip->cchTextMax);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump(void)
{
    MSG msg;
    while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
}

int main(void)
{
    INITCOMMONCONTROLSEX icc = { sizeof(icc), ICC_LISTVIEW_CLASSES };
    WNDCLASSW wc = { 0 };
    LVITEMW item = { LVIF_TEXT };
    HWND parent, list, tip;
    RECT r;
    POINT pt;
    LPARAM at;
    static const struct { UINT msg; WPARAM wp; const char *what; } enders[] = {
        { WM_RBUTTONDOWN, MK_RBUTTON, "a right click (the context menu) ends the tip" },
        { WM_LBUTTONDOWN, MK_LBUTTON, "a left click ends it" },
        { WM_KEYDOWN, VK_DOWN, "a key ends it" },
        { WM_VSCROLL, SB_LINEDOWN, "scrolling ends it" },
    };
    unsigned int i;

    InitCommonControlsEx(&icc);
    wc.lpfnWndProc = parent_proc;
    wc.lpszClassName = L"itparent";
    RegisterClassW(&wc);
    parent = CreateWindowW(L"itparent", L"it", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 500, 400, 0, 0, 0, 0);
    list = CreateWindowW(WC_LISTVIEWW, L"", WS_CHILD | WS_VISIBLE | LVS_REPORT, 0, 0, 480, 360, parent, 0, 0, 0);
    { LVCOLUMNW col = { LVCF_WIDTH | LVCF_TEXT, 0, 200, (WCHAR *)L"Name" }; ListView_InsertColumn(list, 0, &col); }
    item.pszText = (WCHAR *)L"First"; item.iItem = 0; ListView_InsertItem(list, &item);
    item.pszText = (WCHAR *)L"Second"; item.iItem = 1; ListView_InsertItem(list, &item);
    ListView_SetExtendedListViewStyle(list, LVS_EX_INFOTIP);
    ListView_GetItemRect(list, 0, &r, LVIR_LABEL);
    at = MAKELPARAM((r.left + r.right) / 2, (r.top + r.bottom) / 2);

    for (i = 0; i < ARRAY_SIZE(enders); i++)
    {
        SendMessageW(list, WM_MOUSEMOVE, 0, at);
        SendMessageW(list, WM_MOUSEHOVER, 0, at);
        pump();
        tip = (HWND)SendMessageW(list, LVM_GETTOOLTIPS, 0, 0);
        if (!i)
        {
            check(tip && IsWindowVisible(tip), "hovering an item shows its info tip");
            if (tip)
            {
                GetWindowRect(tip, &r);
                pt.x = (r.left + r.right) / 2; pt.y = (r.top + r.bottom) / 2;
                check(SendMessageW(tip, WM_NCHITTEST, 0, MAKELPARAM(pt.x, pt.y)) == HTTRANSPARENT,
                      "the tip lets the mouse through (HTTRANSPARENT)");
            }
        }
        if (!tip || !IsWindowVisible(tip)) { check(0, "tip shown again"); continue; }
        /* the button comes up at once: the list view watches for a drag until it does */
        if (enders[i].msg == WM_LBUTTONDOWN) PostMessageW(list, WM_LBUTTONUP, 0, at);
        if (enders[i].msg == WM_RBUTTONDOWN) PostMessageW(list, WM_RBUTTONUP, 0, at);
        SendMessageW(list, enders[i].msg, enders[i].wp, enders[i].msg == WM_KEYDOWN || enders[i].msg == WM_VSCROLL ? 0 : at);
        pump();
        check(!IsWindowVisible(tip), enders[i].what);
        SendMessageW(list, WM_MOUSELEAVE, 0, 0);
    }
    /* another window active (a dialog the list's window opened): no tip */
    {
        HWND other = CreateWindowW(L"itparent", L"other", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 50, 50, 200, 100, 0, 0, 0, 0);
        SetActiveWindow(other);
        pump();
        SendMessageW(list, WM_MOUSEMOVE, 0, at);
        SendMessageW(list, WM_MOUSEHOVER, 0, at);
        pump();
        tip = (HWND)SendMessageW(list, LVM_GETTOOLTIPS, 0, 0);
        check(GetActiveWindow() == other && (!tip || !IsWindowVisible(tip)), "with another window active, hovering shows no tip");
    }
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    fflush(stdout);
    return failures ? 1 : 0;
}
