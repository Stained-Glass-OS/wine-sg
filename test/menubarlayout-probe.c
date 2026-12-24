/* menubarlayout-probe.c: a menu bar's layout (patches/sg/win32u/8987; test/menubarlayout-gate.sh). Owner-drawn bar items; what
 * GetMenuItemRect, MenuItemFromPoint and WM_NCCALCSIZE may do. A crash leaves no "done" line. By w12apps1. */
#include <windows.h>
#include <stdio.h>
static int in_calc, measured, drawn, drawn_in_calc, fails;
static void ok(int c, const char *t) { printf("%s %s\n", c ? "PASS" : "FAIL", t); fflush(stdout); fails += !c; }
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    LRESULT r;
    if (m == WM_MEASUREITEM) { MEASUREITEMSTRUCT *i = (void *)l; i->itemWidth = 50; i->itemHeight = 18; measured++; return TRUE; }
    if (m == WM_DRAWITEM) { drawn++; if (in_calc) drawn_in_calc++; return TRUE; }
    if (m == WM_NCCALCSIZE) { in_calc++; r = DefWindowProcA(h, m, w, l); in_calc--; return r; }
    return DefWindowProcA(h, m, w, l);
}
static void pump(void) { MSG m; DWORD t = GetTickCount(); while (GetTickCount() - t < 300) { while (PeekMessageA(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&m); Sleep(10); } }
int main(void)
{
    WNDCLASSA c = {0}; HMENU bar = CreateMenu(), bar2 = CreateMenu(); HWND h; RECT r[4], wr; POINT o = {0, 0}; int i, good; BOOL b;
    c.lpfnWndProc = proc; c.hInstance = GetModuleHandleA(0); c.lpszClassName = "mbar"; c.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1); RegisterClassA(&c);
    for (i = 0; i < 3; i++) { AppendMenuA(bar, MF_OWNERDRAW, 100 + i, (char *)(INT_PTR)i); AppendMenuA(bar2, MF_STRING, 200 + i, "Entry"); }
    h = CreateWindowA("mbar", "menubar", WS_OVERLAPPEDWINDOW, 100, 100, 500, 300, 0, bar, 0, 0);
    b = GetMenuItemRect(h, bar, 1, &r[0]); ok(b, "GetMenuItemRect before the window is shown");
    ShowWindow(h, SW_SHOW); UpdateWindow(h); pump();
    ok(measured && drawn, "items measured and drawn"); ok(!drawn_in_calc, "nothing drawn during WM_NCCALCSIZE");
    drawn_in_calc = 0; SetWindowPos(h, 0, 0, 0, 450, 280, SWP_NOMOVE | SWP_NOZORDER | SWP_FRAMECHANGED); pump();
    ok(!drawn_in_calc, "nothing drawn during WM_NCCALCSIZE of a resize");
    AppendMenuA(bar, MF_OWNERDRAW, 103, (char *)3);          /* the height is invalid until the next DrawMenuBar */
    measured = 0; b = GetMenuItemRect(h, bar, 3, &r[3]); ok(b, "GetMenuItemRect after a new owner-drawn item");
    AppendMenuA(bar, MF_OWNERDRAW, 104, (char *)4);
    GetWindowRect(h, &wr); i = MenuItemFromPoint(h, bar, (POINT){wr.left + 12, wr.top + 40}); printf("MenuItemFromPoint %d\n", i); ok(1, "MenuItemFromPoint after a new owner-drawn item");
    DrawMenuBar(h); pump();
    for (i = 0, good = 1; i < 4; i++) { GetMenuItemRect(h, bar, i, &r[i]); printf("item %d: %ld,%ld %ldx%ld\n", i, r[i].left, r[i].top, r[i].right - r[i].left, r[i].bottom - r[i].top); if (r[i].right <= r[i].left || (i && r[i].left < r[i - 1].right)) good = 0; }
    ok(good, "items side by side"); ClientToScreen(h, &o); ok(r[0].bottom <= o.y && r[0].top >= o.y - 40, "the bar is right above the client area");
    /* a menu asked about before any WM_NCCALCSIZE laid it out (what LCL programs do) */
    SetMenu(h, 0); pump(); DestroyWindow(h);
    h = CreateWindowA("mbar", "menubar2", WS_POPUP | WS_CAPTION, 100, 100, 500, 300, 0, 0, 0, 0); ShowWindow(h, SW_SHOW); pump();
    SetMenu(h, bar2); for (i = 0; i < 3; i++) GetMenuItemRect(h, bar2, i, &r[i]); DrawMenuBar(h); pump();
    for (i = 0, good = 1; i < 3; i++) { GetMenuItemRect(h, bar2, i, &r[i]); printf("text item %d: %ld,%ld %ldx%ld\n", i, r[i].left, r[i].top, r[i].right - r[i].left, r[i].bottom - r[i].top); if (r[i].right <= r[i].left || (i && r[i].left < r[i - 1].right)) good = 0; }
    ok(good, "text items side by side"); printf("done %d\n", fails); return fails;
}
