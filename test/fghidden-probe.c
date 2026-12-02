/* The window the system activates as another thread's window goes is hidden before its thread takes
 * it (patches/sg/8322; ledger i1415), run by test/fghidden-gate.sh. Notepad++'s Find in Files: the
 * progress window (its own thread) closes, the system picks the Find dialog to activate, and the main
 * thread hides that dialog before it sees the activation. The foreground must not stay on the hidden
 * dialog (nor fall to the desktop): its owner, the main window, is activated. */
#include <windows.h>
#include <stdio.h>

static HWND mainwnd, dialog, progress;
static HANDLE destroyed, proceed;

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

static DWORD WINAPI progress_thread(void *arg)
{
    MSG msg;
    progress = CreateWindowExW(WS_EX_TOOLWINDOW, L"fghid", L"progress", WS_POPUP | WS_CAPTION | WS_VISIBLE,
                               100, 100, 300, 100, 0, 0, 0, 0);
    SetForegroundWindow(progress);
    while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
    WaitForSingleObject(proceed, INFINITE);
    DestroyWindow(progress);   /* the system picks the next window: the dialog, of the main thread */
    SetEvent(destroyed);
    return 0;
}

static const char *name(HWND hwnd)
{
    if (!hwnd) return "none";
    if (hwnd == mainwnd) return "main";
    if (hwnd == dialog) return "dialog";
    if (hwnd == progress) return "progress";
    if (hwnd == GetDesktopWindow()) return "desktop";
    return "other";
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    HWND fg;

    wc.lpfnWndProc = DefWindowProcW;
    wc.lpszClassName = L"fghid";
    RegisterClassW(&wc);
    mainwnd = CreateWindowW(L"fghid", L"main", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 500, 400, 0, 0, 0, 0);
    SetForegroundWindow(mainwnd);
    pump(200);
    dialog = CreateWindowW(L"fghid", L"dialog", WS_POPUP | WS_CAPTION | WS_SYSMENU | WS_VISIBLE,
                           50, 50, 300, 200, mainwnd, 0, 0, 0);
    SetActiveWindow(dialog);
    pump(200);
    destroyed = CreateEventW(NULL, FALSE, FALSE, NULL);
    proceed = CreateEventW(NULL, FALSE, FALSE, NULL);
    CreateThread(NULL, 0, progress_thread, NULL, 0, NULL);
    for (int i = 0; i < 100 && GetForegroundWindow() != progress; i++) pump(20);
    pump(200);
    printf("progress: foreground=%s\n", name(GetForegroundWindow()));
    SetEvent(proceed);
    WaitForSingleObject(destroyed, 5000);   /* no messages: the activation waits in the queue */
    ShowWindow(dialog, SW_HIDE);            /* the program hides its dialog meanwhile */
    pump(500);
    fg = GetForegroundWindow();
    printf("after: foreground=%s visible=%d active=%s\n", name(fg), fg ? IsWindowVisible(fg) : 0,
           name(GetActiveWindow()));
    fflush(stdout);
    return 0;
}
