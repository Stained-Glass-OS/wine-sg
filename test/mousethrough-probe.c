/* test/mousethrough-gate.sh (patches/sg/8336): a window answering HTTRANSPARENT passes the mouse
 * to the window under it in its thread. A main window with a child list area; an owned topmost
 * popup over it that answers HTTRANSPARENT (as File Explorer's info tip, TTF_TRANSPARENT); and
 * another topmost window elsewhere, made first, so that it comes between the popup and its owner
 * in the z-order (as the taskbar does). A real click (SendInput) and moves on the popup must
 * reach the child under it. */
#include <windows.h>
#include <stdio.h>

static int child_down, child_moves, popup_down;

static LRESULT CALLBACK child_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_LBUTTONDOWN) child_down++;
    if (msg == WM_MOUSEMOVE) child_moves++;
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static LRESULT CALLBACK popup_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_NCHITTEST) return HTTRANSPARENT;
    if (msg == WM_LBUTTONDOWN) popup_down++;
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG m;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) { TranslateMessage(&m); DispatchMessageW(&m); }
        Sleep(10);
    }
}

static void mouse(int x, int y, DWORD flags)
{
    INPUT in = { INPUT_MOUSE };
    in.mi.dx = x * 65535 / (GetSystemMetrics(SM_CXSCREEN) - 1);
    in.mi.dy = y * 65535 / (GetSystemMetrics(SM_CYSCREEN) - 1);
    in.mi.dwFlags = MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_MOVE | flags;
    SendInput(1, &in, sizeof(in));
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    HWND main_wnd, child, popup, other;
    int fails = 0;

    wc.hInstance = GetModuleHandleW(NULL);
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.hbrBackground = GetStockObject(WHITE_BRUSH);
    wc.lpfnWndProc = DefWindowProcW; wc.lpszClassName = L"mt_main"; RegisterClassW(&wc);
    wc.lpfnWndProc = child_proc; wc.lpszClassName = L"mt_child"; RegisterClassW(&wc);
    wc.lpfnWndProc = popup_proc; wc.lpszClassName = L"mt_popup"; RegisterClassW(&wc);

    /* the window between: topmost, elsewhere on the screen, made first */
    other = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, L"mt_main", L"other", WS_POPUP | WS_VISIBLE,
                            600, 600, 100, 50, NULL, NULL, wc.hInstance, NULL);
    main_wnd = CreateWindowExW(0, L"mt_main", L"main", WS_POPUP | WS_VISIBLE, 100, 100, 400, 300,
                               NULL, NULL, wc.hInstance, NULL);
    child = CreateWindowExW(0, L"mt_child", L"", WS_CHILD | WS_VISIBLE, 0, 0, 400, 300, main_wnd, NULL,
                            wc.hInstance, NULL);
    SetForegroundWindow(main_wnd);
    pump(300);
    popup = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, L"mt_popup", L"",
                            WS_POPUP | WS_BORDER, 200, 200, 150, 60, main_wnd, NULL, wc.hInstance, NULL);
    ShowWindow(popup, SW_SHOWNOACTIVATE);
    SetWindowPos(popup, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    pump(300);
    printf("next after the popup is %s\n", GetWindow(popup, GW_HWNDNEXT) == main_wnd ? "its owner" :
           GetWindow(popup, GW_HWNDNEXT) == other ? "the other topmost window" : "something else");

    child_moves = 0;
    mouse(250, 220, 0); pump(150);
    mouse(260, 230, 0); pump(150);
    mouse(270, 225, MOUSEEVENTF_LEFTDOWN); pump(100);
    mouse(270, 225, MOUSEEVENTF_LEFTUP); pump(300);

    printf("child: %d moves, %d clicks; popup: %d clicks\n", child_moves, child_down, popup_down);
    if (child_down == 1) printf("PASS  the click on the transparent popup reached the window under it\n");
    else { printf("FAIL  the click on the transparent popup did not reach the window under it\n"); fails++; }
    if (child_moves > 0) printf("PASS  moves over the transparent popup reached the window under it\n");
    else { printf("FAIL  moves over the transparent popup did not reach the window under it\n"); fails++; }
    if (!popup_down) printf("PASS  the transparent popup itself got no click\n");
    else { printf("FAIL  the transparent popup took the click\n"); fails++; }
    DestroyWindow(popup); DestroyWindow(main_wnd); DestroyWindow(other);
    printf("RESULT: %s\n", fails ? "FAIL" : "PASS");
    return fails;
}
