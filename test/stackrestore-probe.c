/* stackrestore-probe: a window minimized, then given back by the window manager, three times
 * (test/stackrestore-gate.sh). It writes "minimized N" to OUT and waits for the gate to have the
 * window manager restore it; "restored N" when Wine took the window out of its minimized state,
 * "stuck N" when it did not within 5 s. SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((LONG)(end - GetTickCount()) > 0) {
        while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        MsgWaitForMultipleObjects(0, NULL, FALSE, 20, QS_ALLINPUT);
    }
}

static void say(const char *path, const char *fmt, int n)
{
    FILE *f = fopen(path, "a");
    if (!f) return;
    fprintf(f, fmt, n); fputc('\n', f); fclose(f);
}

int wmain(int argc, WCHAR **argv)
{
    char out[MAX_PATH];
    HWND hwnd;
    int i, t;
    if (argc < 2) return 2;
    WideCharToMultiByte(CP_ACP, 0, argv[1], -1, out, sizeof(out), NULL, NULL);
    hwnd = CreateWindowExW(0, L"STATIC", L"Stack Restore Probe", WS_OVERLAPPEDWINDOW, 100, 100, 400, 300, 0, 0, 0, NULL);
    ShowWindow(hwnd, SW_SHOWNORMAL);
    pump(1500);
    for (i = 1; i <= 3; i++) {
        ShowWindow(hwnd, SW_MINIMIZE);
        for (t = 0; t < 100 && !IsIconic(hwnd); t++) pump(50);
        pump(500);
        say(out, "minimized %d", i);
        for (t = 0; t < 100 && IsIconic(hwnd); t++) pump(50);
        say(out, IsIconic(hwnd) ? "stuck %d" : "restored %d", i);
        pump(800);
    }
    say(out, "done %d", 0);
    return 0;
}
