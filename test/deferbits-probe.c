/* deferbits-probe.c: three children (red, green, blue) side by side move one
 * place right in one DeferWindowPos batch; each must show its own colour
 * after the batch is painted. Applied one by one, green copied the red that
 * had just landed on its old place, and blue copied that again.
 * Writes "A rrggbb B rrggbb C rrggbb" to argv[1]. */
#include <windows.h>
#include <stdio.h>

static const COLORREF colours[3] = { RGB(255, 0, 0), RGB(0, 255, 0), RGB(0, 0, 255) };

static LRESULT CALLBACK child_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_ERASEBKGND)
    {
        RECT rc;
        HBRUSH br = CreateSolidBrush(colours[GetWindowLongPtrW(hwnd, GWLP_ID)]);
        GetClientRect(hwnd, &rc);
        FillRect((HDC)wp, &rc, br);
        DeleteObject(br);
        return 1;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG m;
    while ((LONG)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&m); DispatchMessageW(&m); }
        Sleep(20);
    }
}

static COLORREF pixel(HWND hwnd)
{
    HDC dc = GetDC(hwnd);
    COLORREF c = GetPixel(dc, 50, 50);
    ReleaseDC(hwnd, dc);
    return c;
}

int wmain(int argc, WCHAR **argv)
{
    WNDCLASSW wc = {0};
    HWND top, child[3];
    HDWP dwp;
    FILE *f;
    int i;

    wc.lpfnWndProc = child_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"deferbits_child";
    RegisterClassW(&wc);
    wc.lpfnWndProc = DefWindowProcW;
    wc.hbrBackground = GetStockObject(WHITE_BRUSH);
    wc.lpszClassName = L"deferbits_top";
    RegisterClassW(&wc);

    top = CreateWindowExW(0, L"deferbits_top", L"deferbits", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                          50, 50, 500, 200, NULL, NULL, NULL, NULL);
    for (i = 0; i < 3; i++)
        child[i] = CreateWindowExW(0, L"deferbits_child", NULL, WS_CHILD | WS_VISIBLE,
                                   i * 100, 0, 100, 100, top, (HMENU)(INT_PTR)i, NULL, NULL);
    ShowWindow(top, SW_SHOW);
    UpdateWindow(top);
    pump(1500);

    dwp = BeginDeferWindowPos(3);
    for (i = 0; i < 3; i++)
        dwp = DeferWindowPos(dwp, child[i], NULL, (i + 1) * 100, 0, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    EndDeferWindowPos(dwp);
    pump(1500);

    if (!(f = _wfopen(argv[1], L"w"))) return 1;
    fprintf(f, "A %06lx B %06lx C %06lx\n", pixel(child[0]), pixel(child[1]), pixel(child[2]));
    fclose(f);
    DestroyWindow(top);
    return 0;
}
