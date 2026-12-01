/* menuacc-target: a window with a menu bar for test/menuacc-gate.sh
 * Copyright (C) 2026 Stained Glass OS contributors
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR cmd, int show)
{
    WNDCLASSW wc = { 0 };
    HMENU bar = CreateMenu(), file = CreatePopupMenu(), recent = CreatePopupMenu();
    HWND hwnd;
    MSG msg;
    (void)prev; (void)cmd; (void)show;
    AppendMenuW(file, MF_STRING, 1, L"&Open...\tCtrl+O");
    AppendMenuW(file, MF_STRING | MF_GRAYED, 2, L"&Save\tCtrl+S");
    AppendMenuW(file, MF_STRING | MF_CHECKED, 3, L"&Word wrap");
    AppendMenuW(file, MF_SEPARATOR, 0, NULL);
    AppendMenuW(recent, MF_STRING, 10, L"notes.txt");
    AppendMenuW(file, MF_POPUP, (UINT_PTR)recent, L"&Recent");
    AppendMenuW(file, MF_STRING, 4, L"E&xit");
    AppendMenuW(bar, MF_POPUP, (UINT_PTR)file, L"&File");
    wc.lpfnWndProc = proc; wc.hInstance = inst; wc.lpszClassName = L"MenuAccTarget";
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1); wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    RegisterClassW(&wc);
    hwnd = CreateWindowW(L"MenuAccTarget", L"Menu Target", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 100, 100, 500, 300, NULL, bar, inst, NULL);
    SetForegroundWindow(hwnd);
    while (GetMessageW(&msg, NULL, 0, 0) > 0) { TranslateMessage(&msg); DispatchMessageW(&msg); }
    return 0;
}
