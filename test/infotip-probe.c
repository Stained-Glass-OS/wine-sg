/* The list view's info tip (patches/sg/8316, 8319), run by test/infotip-gate.sh: the tip shown on
 * hovering lets the mouse through (HTTRANSPARENT), and a right click (the context menu), a left
 * click, a key or scrolling ends it -- it stayed over the menu and covered its items -- and it shows
 * only while the list's window is active; each item's tip shows that item's text (8337: every
 * tip showed the first one's), and none shows while a context menu is open. */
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

static HWND menu_list;
static LPARAM menu_at;
static int menu_checked, menu_tip_shown;

static LRESULT CALLBACK parent_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_TIMER && wp == 77)
    {
        /* inside the context menu's loop: a hover that comes due now shows no tip */
        HWND tip;
        KillTimer(hwnd, 77);
        SendMessageW(menu_list, WM_MOUSEMOVE, 0, menu_at);
        SendMessageW(menu_list, WM_MOUSEHOVER, 0, menu_at);
        tip = (HWND)SendMessageW(menu_list, LVM_GETTOOLTIPS, 0, 0);
        menu_tip_shown = tip && IsWindowVisible(tip);
        menu_checked = 1;
        EndMenu();
        return 0;
    }
    if (msg == WM_NOTIFY && ((NMHDR *)lp)->code == LVN_GETINFOTIPW)
    {
        NMLVGETINFOTIPW *tip = (NMLVGETINFOTIPW *)lp;
        wsprintfW(tip->pszText, L"Type: Text Document %d", tip->iItem);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

/* the pointer really over the item: TrackMouseEvent posts WM_MOUSELEAVE at once when the cursor is not
 * in the window, as on Windows (Wine 12, a694af30fd); 10.0 waited, and the probe left the cursor elsewhere */
static void point_at(HWND list, LPARAM at)
{
    POINT pt = { (short)LOWORD(at), (short)HIWORD(at) };
    ClientToScreen(list, &pt);
    SetCursorPos(pt.x, pt.y);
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
        point_at(list, at);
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
    /* each item its own text: the first item's tip, then the second's */
    {
        WCHAR buf[128] = L"";
        TTTOOLINFOW ti = { sizeof(ti) };
        RECT r2;
        LPARAM at2;

        ListView_GetItemRect(list, 1, &r2, LVIR_LABEL);
        at2 = MAKELPARAM((r2.left + r2.right) / 2, (r2.top + r2.bottom) / 2);
        point_at(list, at);
        SendMessageW(list, WM_MOUSEMOVE, 0, at);
        SendMessageW(list, WM_MOUSEHOVER, 0, at);
        pump();
        point_at(list, at2);
        SendMessageW(list, WM_MOUSEMOVE, 0, at2);
        SendMessageW(list, WM_MOUSEHOVER, 0, at2);
        pump();
        tip = (HWND)SendMessageW(list, LVM_GETTOOLTIPS, 0, 0);
        ti.lpszText = buf;
        if (tip) SendMessageW(tip, TTM_ENUMTOOLSW, 0, (LPARAM)&ti);
        printf("      second item's tip: %ls\n", buf);
        check(tip && IsWindowVisible(tip) && !lstrcmpW(buf, L"Type: Text Document 1"),
              "the second item's tip has the second item's text");
        SendMessageW(list, WM_MOUSELEAVE, 0, 0);
        pump();
    }
    /* a context menu open: no tip over it */
    {
        HMENU menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 1, L"Open");
        AppendMenuW(menu, MF_STRING, 2, L"Properties");
        SetForegroundWindow(parent);
        pump();
        menu_list = list;
        menu_at = at;
        SetTimer(parent, 77, 200, NULL);
        TrackPopupMenu(menu, TPM_RETURNCMD, 300, 300, 0, parent, NULL);
        DestroyMenu(menu);
        check(menu_checked && !menu_tip_shown, "with a context menu open, hovering shows no tip over it");
        SendMessageW(list, WM_MOUSELEAVE, 0, 0);
        pump();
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
