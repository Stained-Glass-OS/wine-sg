/* tbiconsize-app: a window whose program has a solid magenta icon (32x32 and 16x16, made by
 * test/tbiconsize-gate.sh), for the taskbar button's icon size. SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>

static LRESULT CALLBACK wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR cmd, int show)
{
    WNDCLASSW wc = {0};
    MSG msg;
    (void)prev; (void)cmd; (void)show;
    wc.lpfnWndProc = wndproc;
    wc.hInstance = inst;
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    wc.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(1));
    wc.lpszClassName = L"SgIconSizeApp";
    RegisterClassW(&wc);
    ShowWindow(CreateWindowW(L"SgIconSizeApp", L"Icon Size App", WS_OVERLAPPEDWINDOW, 300, 150, 300, 200,
                             NULL, NULL, inst, NULL), SW_SHOWNORMAL);
    while (GetMessageW(&msg, NULL, 0, 0)) DispatchMessageW(&msg);
    return 0;
}
