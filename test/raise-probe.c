/* two topmost windows, put on top in turn (wine-sg 8993); the order Wine has */
#include <windows.h>
#include <stdio.h>
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) { if (m == WM_MOUSEACTIVATE) return MA_NOACTIVATE; return DefWindowProcW(h, m, w, l); }
static void pump(int ms) { MSG m; DWORD e = GetTickCount() + ms; while (GetTickCount() < e) { while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&m); Sleep(10); } }
int main(void)
{
    WNDCLASSW c = {0}; HWND v, b, h; int i, good = 0; POINT p = {300, 60};
    c.lpfnWndProc = proc; c.lpszClassName = L"zt"; c.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1); RegisterClassW(&c);
    v = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, L"zt", L"ZView", WS_POPUP, 0, 0, 800, 200, 0, 0, 0, 0);
    b = CreateWindowExW(WS_EX_TOPMOST, L"zt", L"ZBar", WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, 200, 40, 300, 90, 0, 0, 0, 0);
    ShowWindow(b, SW_SHOWNOACTIVATE);
    for (i = 0; i < 6; i++) {
        SetWindowPos(v, HWND_TOPMOST, 0, 0, 800, 200, SWP_NOACTIVATE | SWP_SHOWWINDOW);
        SetWindowPos(b, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE);
        pump(500);
        for (h = GetTopWindow(0); h && h != v && h != b; h = GetWindow(h, GW_HWNDNEXT));
        if (h == b && WindowFromPoint(p) == b) good++;
    }
    printf("%s  Wine: the window put on top last is on top, %d of 6 times\n", good == 6 ? "PASS" : "FAIL", good); fflush(stdout);
    pump(6000); return 0;
}
