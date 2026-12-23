/* List view hot tracking and LVS_EX_UNDERLINEHOT / UNDERLINECOLD (patches/sg/8312; ledger
 * i1174), run by test/lvunderline-gate.sh. The list view never tracked the item under the
 * pointer (LVM_GETHOTITEM stayed -1) and never underlined: File Explorer's "Single-click to open
 * an item" showed no underlined titles. The parent's custom draw reads the font the list view
 * selected for each item before it asks (as Windows does, so a program may still choose its own).
 *   lvunderline-probe.exe */
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok) failures++;
}

static HWND list;
static int underlined[2], painted[2];

static LRESULT CALLBACK parent_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_NOTIFY && ((NMHDR *)lp)->code == NM_CUSTOMDRAW)
    {
        NMLVCUSTOMDRAW *cd = (NMLVCUSTOMDRAW *)lp;
        if (cd->nmcd.dwDrawStage == CDDS_PREPAINT) return CDRF_NOTIFYITEMDRAW;
        if (cd->nmcd.dwDrawStage == CDDS_ITEMPREPAINT && cd->nmcd.dwItemSpec < 2)
        {
            LOGFONTW lf;
            GetObjectW(GetCurrentObject(cd->nmcd.hdc, OBJ_FONT), sizeof(lf), &lf);
            underlined[cd->nmcd.dwItemSpec] = lf.lfUnderline;
            painted[cd->nmcd.dwItemSpec] = 1;
        }
        return CDRF_DODEFAULT;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void repaint(void)
{
    MSG msg;
    painted[0] = painted[1] = underlined[0] = underlined[1] = 0;
    InvalidateRect(list, NULL, TRUE);
    UpdateWindow(list);
    while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
}

static void hover_item0(void)
{
    RECT r;
    POINT pt;
    ListView_GetItemRect(list, 0, &r, LVIR_LABEL);
    /* the pointer really over the item: TrackMouseEvent posts WM_MOUSELEAVE at once when the cursor is
     * not in the window, as on Windows (Wine 12, a694af30fd), and the repaint's pump took it */
    pt.x = (r.left + r.right) / 2; pt.y = (r.top + r.bottom) / 2;
    ClientToScreen(list, &pt);
    SetCursorPos(pt.x, pt.y);
    SendMessageW(list, WM_MOUSEMOVE, 0, MAKELPARAM((r.left + r.right) / 2, (r.top + r.bottom) / 2));
}

int main(void)
{
    INITCOMMONCONTROLSEX icc = { sizeof(icc), ICC_LISTVIEW_CLASSES };
    WNDCLASSW wc = { 0 };
    LVITEMW item = { LVIF_TEXT };
    HWND parent;

    InitCommonControlsEx(&icc);
    wc.lpfnWndProc = parent_proc;
    wc.lpszClassName = L"lvuparent";
    RegisterClassW(&wc);
    parent = CreateWindowW(L"lvuparent", L"lvu", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 500, 400, 0, 0, 0, 0);
    list = CreateWindowW(WC_LISTVIEWW, L"", WS_CHILD | WS_VISIBLE | LVS_REPORT, 0, 0, 480, 360, parent, 0, 0, 0);
    { LVCOLUMNW col = { LVCF_WIDTH | LVCF_TEXT, 0, 200, (WCHAR *)L"Name" }; ListView_InsertColumn(list, 0, &col); }
    item.pszText = (WCHAR *)L"First"; item.iItem = 0; ListView_InsertItem(list, &item);
    item.pszText = (WCHAR *)L"Second"; item.iItem = 1; ListView_InsertItem(list, &item);

    ListView_SetExtendedListViewStyle(list, LVS_EX_TRACKSELECT | LVS_EX_ONECLICKACTIVATE | LVS_EX_UNDERLINEHOT);
    hover_item0();
    check(ListView_GetHotItem(list) == 0, "the item under the pointer is the hot item (LVM_GETHOTITEM)");
    repaint();
    check(painted[0] && painted[1], "both items painted");
    check(underlined[0] && !underlined[1], "UNDERLINEHOT: the hot item's text underlined, the other not");

    ListView_SetExtendedListViewStyle(list, LVS_EX_TRACKSELECT | LVS_EX_TWOCLICKACTIVATE | LVS_EX_UNDERLINECOLD);
    hover_item0();
    repaint();
    check(!underlined[0] && underlined[1], "UNDERLINECOLD (two-click activate): the other items underlined, not the hot one");

    ListView_SetExtendedListViewStyle(list, LVS_EX_TRACKSELECT | LVS_EX_UNDERLINEHOT);
    hover_item0();
    repaint();
    check(!underlined[0] && !underlined[1], "UNDERLINEHOT without click activation: nothing underlined (as Windows)");

    ListView_SetExtendedListViewStyle(list, LVS_EX_TRACKSELECT | LVS_EX_ONECLICKACTIVATE | LVS_EX_UNDERLINEHOT);
    hover_item0();
    SetCursorPos(900, 700);   /* the pointer really leaves (outside the window), as the message says */
    {
        /* the pointer's moves (over the item, then away) come first, as they would */
        MSG msg;
        DWORD end = GetTickCount() + 300;
        while ((LONG)(end - GetTickCount()) > 0)
        {
            while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
            Sleep(20);
        }
    }
    SendMessageW(list, WM_MOUSELEAVE, 0, 0);
    check(ListView_GetHotItem(list) == -1, "the pointer leaving: no hot item");
    repaint();
    check(!underlined[0], "...and nothing underlined");

    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    fflush(stdout);
    return failures ? 1 : 0;
}
