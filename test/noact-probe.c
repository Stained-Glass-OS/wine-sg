/* a click on a window that will not be activated (wine-sg 8994). "edit": a window to type in; "bar": a toolbar with a button */
#include <windows.h>
#include <stdio.h>
static HWND edit; static int bar, act = MA_NOACTIVATE;
static void say(const char *t) { HWND f = GetForegroundWindow(); char n[64] = ""; GetWindowTextA(f, n, 64); printf("%s fg=%s\n", t, n); fflush(stdout); }
static WNDPROC oldb;
static LRESULT CALLBACK bproc(HWND h, UINT m, WPARAM w, LPARAM l) { LRESULT r = 0;
    if (m == WM_LBUTTONDOWN || m == WM_LBUTTONUP) say(m == WM_LBUTTONDOWN ? "press" : "release");
    if (m == WM_LBUTTONDOWN) { SetTimer(GetParent(h), 7, 300, 0); } return CallWindowProcA(oldb, h, m, w, l); }
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    if (bar && m == WM_MOUSEACTIVATE && act) return act;
    if (m == WM_COMMAND && bar && HIWORD(w) == BN_CLICKED) { say("clicked"); return 0; }
    if (m == WM_TIMER && w == 7) { KillTimer(h, 7); say("held"); return 0; }
    if (m == WM_TIMER && w == 8) { char b[64]; GetWindowTextA(edit, b, 64); printf("text=%s\n", b); fflush(stdout); return 0; }
    return DefWindowProcA(h, m, w, l);
}
int main(int c, char **v)
{
    WNDCLASSA k = {0}; MSG m; HWND h, b; RECT r;
    bar = strcmp(v[1], "edit"); if (!strcmp(v[1], "plain")) act = 0;
    k.lpfnWndProc = proc; k.lpszClassName = "noact"; k.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1); RegisterClassA(&k);
    if (!bar) {
        h = CreateWindowA("noact", "TYPE", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 20, 20, 400, 200, 0, 0, 0, 0);
        edit = CreateWindowA("edit", "", WS_CHILD | WS_VISIBLE, 5, 5, 300, 24, h, 0, 0, 0); SetForegroundWindow(h); SetFocus(edit); SetTimer(h, 8, 300, 0);
    } else {
        int y = act ? 300 : 420;
        h = CreateWindowExA(WS_EX_TOPMOST, "noact", act ? "BAR" : "PLAIN", WS_POPUP, 20, y, 300, 80, 0, 0, 0, 0);
        b = CreateWindowA("button", "x", WS_CHILD | WS_VISIBLE, 10, 10, 100, 40, h, (HMENU)5, 0, 0);
        oldb = (WNDPROC)SetWindowLongPtrA(b, GWLP_WNDPROC, (LONG_PTR)bproc); ShowWindow(h, SW_SHOWNOACTIVATE);
    }
    printf("up\n"); fflush(stdout);
    while (GetMessageA(&m, 0, 0, 0)) { TranslateMessage(&m); DispatchMessageA(&m); }
    return 0;
}
