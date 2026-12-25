/* threaddraw-probe MODE : a window whose thread sits in GetMessage. After 1.5 s it is drawn red over blue once,
 * then nothing happens any more. MODE: "ui" the window's own thread draws; else a thread that only draws, with
 * FillRect or BitBlt ("blt"), into a window with a pixel format as WPF's ("pf"), or keeping its DC and calling
 * GdiFlush ("keepdc flush"). "many": 40 windows, drawn in turn by a thread that has 40 windows of its own, before
 * one GdiFlush. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
static HWND w; static const char *mode; static int msgs;
static void draw(void)
{
    RECT r; HDC dc; HBRUSH b = CreateSolidBrush(RGB(255, 0, 0)); GetClientRect(w, &r); dc = GetDC(w);
    if (strstr(mode, "blt")) { HDC m = CreateCompatibleDC(dc); HBITMAP bm = CreateCompatibleBitmap(dc, r.right, r.bottom); SelectObject(m, bm); FillRect(m, &r, b); BitBlt(dc, 0, 0, r.right, r.bottom, m, 0, 0, SRCCOPY); DeleteDC(m); DeleteObject(bm); }
    else FillRect(dc, &r, b);
    if (strstr(mode, "flush")) GdiFlush();
    if (!strstr(mode, "keepdc")) ReleaseDC(w, dc);
}
static HWND grid[40];
static DWORD WINAPI many(void *arg)
{
    HBRUSH b = CreateSolidBrush(RGB(255, 0, 0)); RECT r = { 0, 0, 20, 20 }; HDC dc[40]; MSG m; HANDLE ready = arg; int i;
    for (i = 0; i < 40; i++) CreateWindowA("late", "own", WS_POPUP | WS_VISIBLE, 400 + i % 8 * 30, 100 + i / 8 * 30, 20, 20, 0, 0, 0, 0);
    while (PeekMessageA(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&m);
    SetEvent(ready); Sleep(1500);
    for (i = 0; i < 40; i++) FillRect(dc[i] = GetDC(grid[i]), &r, b);
    GdiFlush(); printf("drawn\n"); fflush(stdout); Sleep(INFINITE); return dc[0] != 0;
}
static DWORD WINAPI worker(void *arg) { Sleep(1500); draw(); printf("drawn\n"); fflush(stdout); Sleep(INFINITE); return 0; }
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM a, LPARAM b)
{
    if (m == WM_PAINT) { PAINTSTRUCT p; HBRUSH br = CreateSolidBrush(RGB(0, 0, 255)); HDC dc = BeginPaint(h, &p); FillRect(dc, &p.rcPaint, br); EndPaint(h, &p); return 0; }
    if (m == WM_TIMER) { KillTimer(h, 1); draw(); printf("drawn\n"); fflush(stdout); return 0; }
    return DefWindowProcA(h, m, a, b);
}
int main(int c, char **v)
{
    WNDCLASSA k = { 0 }; MSG m; mode = c > 1 ? v[1] : "fill"; k.lpfnWndProc = proc; k.lpszClassName = "late"; RegisterClassA(&k);
    if (!strcmp(mode, "many"))
    {
        HANDLE ready = CreateEventA(NULL, FALSE, FALSE, NULL); int i;
        CreateThread(NULL, 0, many, ready, 0, NULL); WaitForSingleObject(ready, 20000);
        for (i = 0; i < 40; i++) UpdateWindow(grid[i] = CreateWindowA("late", "late", WS_POPUP | WS_VISIBLE, 100 + i % 8 * 30, 100 + i / 8 * 30, 20, 20, 0, 0, 0, 0));
        while (GetMessageA(&m, 0, 0, 0) > 0) DispatchMessageA(&m);
        return 0;
    }
    w = CreateWindowA("late", "late", WS_POPUP | WS_VISIBLE, 100, 100, 200, 200, 0, 0, 0, 0); UpdateWindow(w);
    if (strstr(mode, "pf"))
    {
        PIXELFORMATDESCRIPTOR p = { sizeof(p), 1, PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER, PFD_TYPE_RGBA, 24 }; HDC dc = GetDC(w); int f = ChoosePixelFormat(dc, &p);
        printf("pixel format %d %d\n", f, SetPixelFormat(dc, f, &p)); fflush(stdout); ReleaseDC(w, dc); InvalidateRect(w, NULL, FALSE); UpdateWindow(w);
    }
    if (strstr(mode, "ui")) SetTimer(w, 1, 1500, NULL); else CreateThread(NULL, 0, worker, NULL, 0, NULL);
    while (GetMessageA(&m, 0, 0, 0) > 0) DispatchMessageA(&m);
    return 0;
}
