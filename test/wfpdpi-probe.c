/* test/wfpdpi-gate.sh (patches/sg/8346): WindowFromPoint for a per-monitor (v2) DPI aware program on a
 * monitor of another scale than the main one. A window maximized on the monitor at x=2700 (the 1080p one);
 * prints its rect, the DPI of the point's monitor, and a grid of WindowFromPoint over it: W = the
 * window, o = another, . = none. */
#include <windows.h>
#include <shellscalingapi.h>
#include <stdio.h>

static HMONITOR second;

static BOOL CALLBACK show_monitor(HMONITOR m, HDC dc, LPRECT r, LPARAM l)
{
    MONITORINFO mi = { sizeof(mi) };
    UINT dx = 0, dy = 0;
    GetMonitorInfoW(m, &mi);
    GetDpiForMonitor(m, 0, &dx, &dy);
    printf("MON %ld %ld %ld %ld dpi %u\n", mi.rcMonitor.left, mi.rcMonitor.top, mi.rcMonitor.right, mi.rcMonitor.bottom, dx);
    if (!(mi.dwFlags & MONITORINFOF_PRIMARY)) second = m;
    return TRUE;
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    MONITORINFO mi = { sizeof(mi) };
    POINT at = { 2700, 100 };
    HMONITOR mon;
    HWND win;
    RECT r;
    MSG m;
    DWORD end;
    int x, y, misses = 0, hits = 0;

    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    EnumDisplayMonitors(NULL, NULL, show_monitor, 0);
    mon = MonitorFromPoint(at, MONITOR_DEFAULTTONEAREST);
    printf("FROMPOINT %s\n", mon == second ? "second" : "other");
    GetMonitorInfoW(second ? second : mon, &mi);
    wc.lpfnWndProc = DefWindowProcW;
    wc.lpszClassName = L"wfpdpi";
    wc.hbrBackground = GetStockObject(WHITE_BRUSH);
    RegisterClassW(&wc);
    win = CreateWindowW(L"wfpdpi", L"wfpdpi", WS_OVERLAPPEDWINDOW, mi.rcWork.left + 50, mi.rcWork.top + 50, 400, 300,
                        0, 0, 0, 0);
    ShowWindow(win, SW_SHOWNORMAL);
    end = GetTickCount() + 1000;
    while (GetTickCount() < end) { while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&m); Sleep(20); }
    GetWindowRect(win, &r);
    printf("NORMAL %ld %ld %ld %ld\n", r.left, r.top, r.right, r.bottom);
    ShowWindow(win, SW_MAXIMIZE);
    end = GetTickCount() + 2000;
    while (GetTickCount() < end) { while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&m); Sleep(20); }
    GetWindowRect(win, &r);
    printf("MONITOR %ld %ld %ld %ld\n", mi.rcMonitor.left, mi.rcMonitor.top, mi.rcMonitor.right, mi.rcMonitor.bottom);
    printf("WINDOW %ld %ld %ld %ld dpi %u\n", r.left, r.top, r.right, r.bottom, GetDpiForWindow(win));
    for (y = r.top + 40; y < r.bottom - 10; y += 150)
    {
        printf("ROW ");
        for (x = r.left + 40; x < r.right - 10; x += 150)
        {
            POINT pt = { x, y };
            HWND h = WindowFromPoint(pt);
            if (h == win) hits++; else misses++;
            printf("%c", h == win ? 'W' : h ? 'o' : '.');
        }
        printf("\n");
    }
    printf("HITS %d MISSES %d\n", hits, misses);
    DestroyWindow(win);
    return 0;
}
