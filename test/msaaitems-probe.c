/* msaaitems-probe: what a screen reader in another process reads of standard
 * controls through oleacc's proxies (wine-sg 9356, 9357):
 *   - the desktop's accFocus is the focused control's client object, whose own
 *     accFocus is its focused item (UI Automation's GetFocusedElement)
 *   - a list box: a list of its items (child ids), named by their text, the
 *     selected one selected and focused, their place
 *   - a list view (report): its items named by their label, the other columns
 *     the description ("Size: 3 KB")
 *   - a combo box and a track bar named by the label before them, their value
 *     the selection and the position
 *   - EVENT_OBJECT_FOCUS for the item the keyboard moves to in a list box, and
 *     for the focused item of a list view (9357)
 *   - a tree view as an outline, its items by the tree view's own child ids
 *     (TVM_MAPHTREEITEMTOACCID, 9357), the keyboard's item's focus event
 *
 *   msaaitems-probe.exe          the reader: starts "serve", prints PASS/FAIL, RESULT: PASS
 *   msaaitems-probe.exe serve    the window with the controls
 *
 * Copyright (C) 2026 Stained Glass OS contributors
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <ole2.h>
#include <oleacc.h>
#include <stdio.h>

#define WM_PROBE_DOWN  (WM_APP + 1)
#define WM_PROBE_LVFOC (WM_APP + 2)
#define WM_PROBE_TVSEL (WM_APP + 3)

static int failures;
static void ok(int cond, const char *what)
{
    printf("%s  %s\n", cond ? "PASS" : "FAIL", what);
    if (!cond) failures++;
    fflush(stdout);
}

/* ---- the window ---------------------------------------------------------------------------------- */
static HWND g_lb, g_lv, g_tv;
static HTREEITEM g_tv_work;

static LRESULT CALLBACK serve_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_PROBE_DOWN)
    {
        SetFocus(g_lb);
        SendMessageW(g_lb, WM_KEYDOWN, VK_DOWN, 0);
        return 0;
    }
    if (msg == WM_PROBE_LVFOC)
    {
        LVITEMW it = { 0 };
        SetFocus(g_lv);
        it.stateMask = LVIS_FOCUSED | LVIS_SELECTED;
        it.state = LVIS_FOCUSED | LVIS_SELECTED;
        SendMessageW(g_lv, LVM_SETITEMSTATE, 1, (LPARAM)&it);
        return 0;
    }
    if (msg == WM_PROBE_TVSEL)
    {
        SetFocus(g_tv);
        SendMessageW(g_tv, TVM_SELECTITEM, TVGN_CARET, (LPARAM)g_tv_work);
        return 0;
    }
    if (msg == WM_DESTROY) PostQuitMessage(0);
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static int serve(void)
{
    WNDCLASSW wc = { 0 };
    HWND main, c;
    LVCOLUMNW col = { 0 };
    LVITEMW it = { 0 };
    MSG msg;
    INITCOMMONCONTROLSEX icc = { sizeof(icc), ICC_LISTVIEW_CLASSES | ICC_BAR_CLASSES };

    InitCommonControlsEx(&icc);
    wc.lpfnWndProc = serve_proc;
    wc.lpszClassName = L"MsaaItemsServe";
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    RegisterClassW(&wc);
    main = CreateWindowExW(0, wc.lpszClassName, L"MSAA items", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 20, 20, 600, 400,
                           NULL, NULL, NULL, NULL);
    g_lb = CreateWindowExW(0, L"LISTBOX", NULL, WS_CHILD | WS_VISIBLE | WS_BORDER | LBS_NOTIFY, 10, 10, 150, 100, main,
                           (HMENU)1, NULL, NULL);
    SendMessageW(g_lb, LB_ADDSTRING, 0, (LPARAM)L"Red");
    SendMessageW(g_lb, LB_ADDSTRING, 0, (LPARAM)L"Green");
    SendMessageW(g_lb, LB_ADDSTRING, 0, (LPARAM)L"Blue");
    g_lv = CreateWindowExW(0, WC_LISTVIEWW, NULL, WS_CHILD | WS_VISIBLE | WS_BORDER | LVS_REPORT, 180, 10, 300, 120, main,
                           (HMENU)2, NULL, NULL);
    col.mask = LVCF_TEXT | LVCF_WIDTH;
    col.cx = 120;
    col.pszText = (WCHAR *)L"Name";
    SendMessageW(g_lv, LVM_INSERTCOLUMNW, 0, (LPARAM)&col);
    col.pszText = (WCHAR *)L"Size";
    SendMessageW(g_lv, LVM_INSERTCOLUMNW, 1, (LPARAM)&col);
    it.mask = LVIF_TEXT;
    it.iItem = 0; it.pszText = (WCHAR *)L"notes.txt";
    SendMessageW(g_lv, LVM_INSERTITEMW, 0, (LPARAM)&it);
    it.iItem = 1; it.pszText = (WCHAR *)L"todo.txt";
    SendMessageW(g_lv, LVM_INSERTITEMW, 0, (LPARAM)&it);
    it.iItem = 0; it.iSubItem = 1; it.pszText = (WCHAR *)L"3 KB";
    SendMessageW(g_lv, LVM_SETITEMTEXTW, 0, (LPARAM)&it);
    CreateWindowExW(0, L"STATIC", L"Voice:", WS_CHILD | WS_VISIBLE, 10, 150, 60, 20, main, (HMENU)3, NULL, NULL);
    c = CreateWindowExW(0, L"COMBOBOX", NULL, WS_CHILD | WS_VISIBLE | CBS_DROPDOWNLIST, 80, 150, 150, 200, main,
                        (HMENU)4, NULL, NULL);
    SendMessageW(c, CB_ADDSTRING, 0, (LPARAM)L"Alpha");
    SendMessageW(c, CB_ADDSTRING, 0, (LPARAM)L"Beta");
    SendMessageW(c, CB_SETCURSEL, 1, 0);
    CreateWindowExW(0, L"STATIC", L"Speed:", WS_CHILD | WS_VISIBLE, 10, 190, 60, 20, main, (HMENU)5, NULL, NULL);
    c = CreateWindowExW(0, TRACKBAR_CLASSW, NULL, WS_CHILD | WS_VISIBLE | TBS_HORZ, 80, 190, 200, 30, main, (HMENU)6,
                        NULL, NULL);
    SendMessageW(c, TBM_SETRANGE, FALSE, MAKELPARAM(0, 20));
    SendMessageW(c, TBM_SETPOS, TRUE, 7);
    g_tv = CreateWindowExW(0, WC_TREEVIEWW, NULL, WS_CHILD | WS_VISIBLE | WS_BORDER | TVS_HASBUTTONS, 300, 150, 200, 120,
                           main, (HMENU)7, NULL, NULL);
    {
        TVINSERTSTRUCTW ins = { 0 };
        HTREEITEM docs;
        ins.hParent = TVI_ROOT; ins.hInsertAfter = TVI_LAST;
        ins.item.mask = TVIF_TEXT; ins.item.pszText = (WCHAR *)L"Documents";
        docs = (HTREEITEM)SendMessageW(g_tv, TVM_INSERTITEMW, 0, (LPARAM)&ins);
        ins.hParent = docs; ins.item.pszText = (WCHAR *)L"Work";
        g_tv_work = (HTREEITEM)SendMessageW(g_tv, TVM_INSERTITEMW, 0, (LPARAM)&ins);
        SendMessageW(g_tv, TVM_EXPAND, TVE_EXPAND, (LPARAM)docs);
    }
    SetForegroundWindow(main);
    SetFocus(g_lb);
    SendMessageW(g_lb, LB_SETCURSEL, 1, 0);
    while (GetMessageW(&msg, NULL, 0, 0) > 0) { TranslateMessage(&msg); DispatchMessageW(&msg); }
    return 0;
}

/* ---- the reader ---------------------------------------------------------------------------------- */
static LONG g_event_child = -1;
static HWND g_event_hwnd;

static void CALLBACK on_event(HWINEVENTHOOK hook, DWORD event, HWND hwnd, LONG obj, LONG child, DWORD thread, DWORD time)
{
    (void)hook; (void)event; (void)thread; (void)time;
    if (obj == OBJID_CLIENT && child > 0) { g_event_hwnd = hwnd; g_event_child = child; }
}

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((LONG)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        Sleep(20);
    }
}

static IAccessible *client_of(HWND hwnd)
{
    IAccessible *acc = NULL;
    if (FAILED(AccessibleObjectFromWindow(hwnd, OBJID_CLIENT, &IID_IAccessible, (void **)&acc))) return NULL;
    return acc;
}

static LONG role_of(IAccessible *acc, LONG child)
{
    VARIANT id, r;
    V_VT(&id) = VT_I4; V_I4(&id) = child;
    VariantInit(&r);
    if (FAILED(IAccessible_get_accRole(acc, id, &r)) || V_VT(&r) != VT_I4) return -1;
    return V_I4(&r);
}

static int text_is(IAccessible *acc, LONG child, int which, const WCHAR *want)
{
    VARIANT id;
    BSTR s = NULL;
    HRESULT hr;
    int ret;
    V_VT(&id) = VT_I4; V_I4(&id) = child;
    hr = which == 0 ? IAccessible_get_accName(acc, id, &s) : which == 1 ? IAccessible_get_accValue(acc, id, &s)
                    : IAccessible_get_accDescription(acc, id, &s);
    ret = hr == S_OK && s && !wcscmp(s, want);
    if (!ret) printf("      got %ls (hr %#lx), want %ls\n", s ? s : L"(null)", hr, want);
    SysFreeString(s);
    return ret;
}

static LONG state_of(IAccessible *acc, LONG child)
{
    VARIANT id, st;
    V_VT(&id) = VT_I4; V_I4(&id) = child;
    VariantInit(&st);
    if (FAILED(IAccessible_get_accState(acc, id, &st)) || V_VT(&st) != VT_I4) return 0;
    return V_I4(&st);
}

int main(int argc, char **argv)
{
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    char self[MAX_PATH], cmd[MAX_PATH + 16];
    HWND main_wnd = NULL, lb, lv, combo, track;
    IAccessible *acc, *desk;
    VARIANT v;
    LONG n = 0;
    HWINEVENTHOOK hook;
    int i;

    if (argc > 1 && !strcmp(argv[1], "serve")) return serve();
    CoInitialize(NULL);
    GetModuleFileNameA(NULL, self, MAX_PATH);
    snprintf(cmd, sizeof(cmd), "\"%s\" serve", self);
    if (!CreateProcessA(self, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) { ok(0, "serve started"); return 1; }
    for (i = 0; i < 100 && !(main_wnd = FindWindowW(L"MsaaItemsServe", NULL)); i++) Sleep(100);
    ok(main_wnd != NULL, "the controls' window (another process)");
    if (!main_wnd) return 1;
    Sleep(1000);
    lb = GetDlgItem(main_wnd, 1); lv = GetDlgItem(main_wnd, 2); combo = GetDlgItem(main_wnd, 4); track = GetDlgItem(main_wnd, 6);

    /* the desktop's focus: the list box's client object, its focus the selected item */
    desk = client_of(GetDesktopWindow());
    VariantInit(&v);
    ok(desk && SUCCEEDED(IAccessible_get_accFocus(desk, &v)) && V_VT(&v) == VT_DISPATCH, "the desktop's focus is an object");
    if (V_VT(&v) == VT_DISPATCH)
    {
        IAccessible *f = NULL;
        HWND fh = NULL;
        VARIANT fv;
        IOleWindow *ow = NULL;
        IDispatch_QueryInterface(V_DISPATCH(&v), &IID_IAccessible, (void **)&f);
        if (f && SUCCEEDED(IAccessible_QueryInterface(f, &IID_IOleWindow, (void **)&ow)))
        {
            IOleWindow_GetWindow(ow, &fh);
            IOleWindow_Release(ow);
        }
        ok(fh == lb && f && role_of(f, CHILDID_SELF) == ROLE_SYSTEM_LIST, "... the focused list box's client object");
        VariantInit(&fv);
        ok(f && SUCCEEDED(IAccessible_get_accFocus(f, &fv)) && V_VT(&fv) == VT_I4 && V_I4(&fv) == 2,
           "... whose focus is its focused item (child 2)");
        if (f) IAccessible_Release(f);
        VariantClear(&v);
    }
    if (desk) IAccessible_Release(desk);

    /* the list box */
    acc = client_of(lb);
    ok(acc && SUCCEEDED(IAccessible_get_accChildCount(acc, &n)) && n == 3, "list box: three children");
    ok(acc && role_of(acc, 2) == ROLE_SYSTEM_LISTITEM, "list box: an item is a list item");
    ok(acc && text_is(acc, 2, 0, L"Green"), "list box: an item's name is its text");
    ok(acc && (state_of(acc, 2) & (STATE_SYSTEM_SELECTED | STATE_SYSTEM_FOCUSED)) == (STATE_SYSTEM_SELECTED | STATE_SYSTEM_FOCUSED),
       "list box: the selected item is selected and focused");
    ok(acc && !(state_of(acc, 1) & STATE_SYSTEM_SELECTED), "list box: the others are not selected");
    {
        LONG x, y, w, h;
        VARIANT id;
        V_VT(&id) = VT_I4; V_I4(&id) = 3;
        ok(acc && SUCCEEDED(IAccessible_accLocation(acc, &x, &y, &w, &h, id)) && w > 0 && h > 0, "list box: an item's location");
    }
    if (acc) IAccessible_Release(acc);

    /* the list view */
    acc = client_of(lv);
    ok(acc && SUCCEEDED(IAccessible_get_accChildCount(acc, &n)) && n == 2, "list view: two children");
    ok(acc && role_of(acc, 1) == ROLE_SYSTEM_LISTITEM, "list view: an item is a list item");
    ok(acc && text_is(acc, 1, 0, L"notes.txt"), "list view: an item's name is its label (another process's memory)");
    ok(acc && text_is(acc, 1, 2, L"Size: 3 KB"), "list view: the other columns are the description");
    if (acc) IAccessible_Release(acc);

    /* the combo box and track bar */
    acc = client_of(combo);
    ok(acc && role_of(acc, CHILDID_SELF) == ROLE_SYSTEM_COMBOBOX, "combo box: role");
    ok(acc && text_is(acc, CHILDID_SELF, 0, L"Voice:"), "combo box: named by its label");
    ok(acc && text_is(acc, CHILDID_SELF, 1, L"Beta"), "combo box: its value is the selection");
    if (acc) IAccessible_Release(acc);
    acc = client_of(track);
    ok(acc && role_of(acc, CHILDID_SELF) == ROLE_SYSTEM_SLIDER, "track bar: role");
    ok(acc && text_is(acc, CHILDID_SELF, 0, L"Speed:"), "track bar: named by its label");
    ok(acc && text_is(acc, CHILDID_SELF, 1, L"7"), "track bar: its value is the position");
    if (acc) IAccessible_Release(acc);

    /* the keyboard moving in the list box; a list view item focused */
    hook = SetWinEventHook(EVENT_OBJECT_FOCUS, EVENT_OBJECT_FOCUS, NULL, on_event, pi.dwProcessId, 0, WINEVENT_OUTOFCONTEXT);
    PostMessageW(main_wnd, WM_PROBE_DOWN, 0, 0);
    pump(1500);
    ok(g_event_hwnd == lb && g_event_child == 3, "EVENT_OBJECT_FOCUS for the item Down moved to (child 3)");
    g_event_hwnd = NULL; g_event_child = -1;
    PostMessageW(main_wnd, WM_PROBE_LVFOC, 0, 0);
    pump(1500);
    ok(g_event_hwnd == lv && g_event_child == 2, "EVENT_OBJECT_FOCUS for the list view's focused item (child 2)");
    /* the tree view: an outline, its item focused by the keyboard says so, by its own child id */
    g_event_hwnd = NULL; g_event_child = -1;
    PostMessageW(main_wnd, WM_PROBE_TVSEL, 0, 0);
    pump(1500);
    ok(g_event_hwnd == GetDlgItem(main_wnd, 7) && g_event_child > 0, "EVENT_OBJECT_FOCUS for the tree view's selected item");
    acc = client_of(GetDlgItem(main_wnd, 7));
    ok(acc && role_of(acc, CHILDID_SELF) == ROLE_SYSTEM_OUTLINE, "tree view: an outline");
    if (acc && g_event_child > 0)
    {
        VARIANT fv;
        ok(role_of(acc, g_event_child) == ROLE_SYSTEM_OUTLINEITEM, "tree view: the item is an outline item");
        ok(text_is(acc, g_event_child, 0, L"Work"), "tree view: the event's child id names the item (another process)");
        ok((state_of(acc, g_event_child) & (STATE_SYSTEM_SELECTED | STATE_SYSTEM_FOCUSED)) == (STATE_SYSTEM_SELECTED | STATE_SYSTEM_FOCUSED),
           "tree view: selected and focused");
        VariantInit(&fv);
        ok(SUCCEEDED(IAccessible_get_accFocus(acc, &fv)) && V_VT(&fv) == VT_I4 && V_I4(&fv) == g_event_child,
           "tree view: its focus is that item");
    }
    if (acc) IAccessible_Release(acc);
    UnhookWinEvent(hook);

    PostMessageW(main_wnd, WM_CLOSE, 0, 0);
    WaitForSingleObject(pi.hProcess, 5000);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
