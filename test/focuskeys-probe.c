/* focuskeys-probe.c (patches/sg/8985; gate focuskeys-gate.sh): stands in for the Start menu (window class
 * SgStartPanel, which explorer posts WM_USER+10 to), has a window on screen, and says what it sees: "START" for each, and the Windows key's
 * state as every program gets it (GetAsyncKeyState) when it changes: "WIN down" / "WIN up". */
#include <windows.h>
#include <stdio.h>

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_USER + 10) { printf("START\n"); fflush(stdout); return 0; }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int wmain(void)
{
    WNDCLASSW wc = {0};
    BOOL last = FALSE, down;
    MSG msg;
    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"SgStartPanel";
    RegisterClassW(&wc);
    CreateWindowExW(0, L"SgStartPanel", L"", WS_POPUP, 0, 0, 1, 1, NULL, NULL, wc.hInstance, NULL);
    CreateWindowExW(0, L"SgStartPanel", L"Focus Keys Gate", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 600, 100, 300, 200, NULL, NULL, wc.hInstance, NULL);
    printf("READY\n");
    fflush(stdout);
    for (;;)
    {
        MsgWaitForMultipleObjects(0, NULL, FALSE, 50, QS_ALLINPUT);
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        down = (GetAsyncKeyState(VK_LWIN) & 0x8000) != 0;
        if (down != last) { printf("WIN %s\n", down ? "down" : "up"); fflush(stdout); }
        last = down;
    }
}
