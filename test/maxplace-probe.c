/* test/maxplace-gate.sh (patches/sg/8347): writing back the placement of a maximized window (as
 * Chromium does after maximizing) leaves it where it is: its default maximized position (-1,-1) is
 * not moved to 0,0. Prints the window's rect before and after. */
#include <windows.h>
#include <stdio.h>

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG m;
    while ((int)(end - GetTickCount()) > 0) { while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&m); Sleep(20); }
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    WINDOWPLACEMENT wp = { sizeof(wp) };
    RECT before, after;
    HWND w;

    wc.lpfnWndProc = DefWindowProcW;
    wc.lpszClassName = L"maxplace";
    RegisterClassW(&wc);
    w = CreateWindowW(L"maxplace", L"maxplace", WS_OVERLAPPEDWINDOW, 100, 100, 400, 300, 0, 0, 0, 0);
    ShowWindow(w, SW_MAXIMIZE);
    pump(800);
    GetWindowRect(w, &before);
    GetWindowPlacement(w, &wp);
    printf("placement show %u max %ld,%ld\n", wp.showCmd, wp.ptMaxPosition.x, wp.ptMaxPosition.y);
    SetWindowPlacement(w, &wp);
    pump(800);
    GetWindowRect(w, &after);
    printf("before %ld,%ld-%ld,%ld after %ld,%ld-%ld,%ld\n", before.left, before.top, before.right, before.bottom,
           after.left, after.top, after.right, after.bottom);
    printf("%s  the maximized window stays where it is\n", EqualRect(&before, &after) ? "PASS" : "FAIL");
    printf("%s  still maximized\n", IsZoomed(w) ? "PASS" : "FAIL");
    printf("RESULT: %s\n", EqualRect(&before, &after) && IsZoomed(w) ? "PASS" : "FAIL");
    DestroyWindow(w);
    return 0;
}
