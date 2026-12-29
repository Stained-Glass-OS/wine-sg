/* a window whose title is eight "&", and how wide the taskbar's and the desktop's fonts have that (wine-sg 8955) */
#include <windows.h>
#include <stdio.h>
static void wide(const char *what, const LOGFONTW *lf) { HDC dc = GetDC(0); SIZE s; SelectObject(dc, CreateFontIndirectW(lf)); GetTextExtentPoint32W(dc, L"&&&&&&&&", 8, &s); printf("%s %ld\n", what, s.cx); fflush(stdout); }
int main(void)
{
    NONCLIENTMETRICSW n = { sizeof(n) }; LOGFONTW lf; MSG m; HWND h;
    SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(n), &n, 0); wide("bar", &n.lfMenuFont);
    SystemParametersInfoW(SPI_GETICONTITLELOGFONT, sizeof(lf), &lf, 0); wide("icon", &lf);
    h = CreateWindowExW(0, L"STATIC", L"&&&&&&&&", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 500, 100, 300, 200, 0, 0, 0, 0);
    SetWindowTextW(h, L"&&&&&&&&"); SetForegroundWindow(h); puts("up"); fflush(stdout);
    while (GetMessageW(&m, 0, 0, 0)) DispatchMessageW(&m);
    return 0;
}
