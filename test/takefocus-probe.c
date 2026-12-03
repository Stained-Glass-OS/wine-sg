/* The window manager offers the focus to the virtual desktop while Wine's foreground is nobody
 * (patches/sg/8323; ledger i1415), run by test/takefocus-gate.sh. The probe's window is in front;
 * the probe makes its thread's active window nobody -- what a program activating its next window
 * across threads looks like for a moment -- and waits while the gate sends WM_TAKE_FOCUS to the
 * desktop's X window. The desktop must not take the foreground; then the program's window is
 * activated again and comes to the front.
 *   takefocus-probe.exe READYFILE GOFILE */
#include <windows.h>
#include <stdio.h>

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        Sleep(10);
    }
}

static const char *name(HWND hwnd, HWND mine)
{
    if (!hwnd) return "none";
    if (hwnd == mine) return "program";
    if (hwnd == GetDesktopWindow()) return "desktop";
    return "other";
}

int main(int argc, char **argv)
{
    WNDCLASSW wc = { 0 };
    HWND w;
    FILE *f;
    int i;

    if (argc < 3) return 2;
    wc.lpfnWndProc = DefWindowProcW;
    wc.lpszClassName = L"sgtakefocus";
    RegisterClassW(&wc);
    w = CreateWindowW(L"sgtakefocus", L"sg takefocus", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 100, 100, 400, 300, 0, 0, 0, 0);
    SetForegroundWindow(w);
    pump(500);
    printf("front: foreground=%s\n", name(GetForegroundWindow(), w));
    SetActiveWindow(NULL);   /* the thread keeps the foreground; its active window is nobody */
    printf("pending: foreground=%s\n", name(GetForegroundWindow(), w));
    fflush(stdout);
    if ((f = fopen(argv[1], "w"))) fclose(f);
    for (i = 0; i < 200 && GetFileAttributesA(argv[2]) == INVALID_FILE_ATTRIBUTES; i++) Sleep(50);
    Sleep(800);              /* the desktop's thread has handled WM_TAKE_FOCUS; no messages pumped here */
    printf("offered: foreground=%s\n", name(GetForegroundWindow(), w));
    SetActiveWindow(w);      /* the program's activation arrives */
    pump(300);
    printf("after: foreground=%s\n", name(GetForegroundWindow(), w));
    fflush(stdout);
    return 0;
}
