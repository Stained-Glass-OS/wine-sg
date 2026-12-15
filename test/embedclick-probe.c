/* embedclick-probe.c (wine-sg 8466, ledger i1513): a click into a window another thread's program put
 * into its own (SetParent without WS_CHILD, as mRemoteNG embeds PuTTY) activates that window and gives
 * it the keyboard, as on Windows (activation goes to the first non-child window up the chain).
 *   embedclick-probe.exe OUTFILE
 * A: an ordinary window with an edit (which has the focus); B, made by a second thread, a WS_POPUP
 * window SetParent'ed into A. A click (SendInput) inside B: B must be the foreground window and its
 * thread's focus; a click into A's edit afterwards: A again. */
#include <windows.h>
#include <stdio.h>

static HWND a_wnd, a_edit, b_wnd;
static HANDLE b_ready;
static FILE *out;

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) { return DefWindowProcW(h, m, w, l); }

static DWORD WINAPI b_thread(void *arg)
{
    MSG msg;
    b_wnd = CreateWindowExW(0, L"SgEmbed", L"embedded", WS_POPUP | WS_VISIBLE, 0, 0, 200, 150, NULL, NULL, NULL, NULL);
    SetEvent(b_ready);
    while (GetMessageW(&msg, NULL, 0, 0)) DispatchMessageW(&msg);
    return 0;
}

static void pump(DWORD ms)
{
    MSG msg; DWORD t = GetTickCount();
    while (GetTickCount() - t < ms) { while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg); Sleep(20); }
}

/* a real click on the X screen (xdotool, through Wine's \\?\unix path): the path a person's click takes */
static void click(int x, int y)
{
    WCHAR cmd[200];
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    swprintf(cmd, 200, L"\\\\?\\unix\\usr\\bin\\xdotool mousemove %d %d click 1", x, y);
    if (CreateProcessW(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi))
    {
        WaitForSingleObject(pi.hProcess, 5000);
        CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    }
}

static HWND focus_of(HWND w)
{
    GUITHREADINFO gti = { sizeof(gti) };
    GetGUIThreadInfo(GetWindowThreadProcessId(w, NULL), &gti);
    return gti.hwndFocus;
}

int main(int argc, char **argv)
{
    WNDCLASSW wc = { 0 };
    RECT r;
    if (argc < 2 || !(out = fopen(argv[1], "w"))) return 2;
    wc.lpfnWndProc = proc; wc.lpszClassName = L"SgEmbed"; wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    RegisterClassW(&wc);
    a_wnd = CreateWindowW(L"SgEmbed", L"host", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 50, 50, 600, 400, NULL, NULL, NULL, NULL);
    a_edit = CreateWindowW(L"Edit", L"", WS_CHILD | WS_VISIBLE | WS_BORDER, 10, 10, 200, 24, a_wnd, NULL, NULL, NULL);
    SetForegroundWindow(a_wnd);
    SetFocus(a_edit);
    b_ready = CreateEventW(NULL, TRUE, FALSE, NULL);
    CreateThread(NULL, 0, b_thread, NULL, 0, NULL);
    WaitForSingleObject(b_ready, 5000);
    SetParent(b_wnd, a_wnd);                        /* as mRemoteNG does: no WS_CHILD */
    MoveWindow(b_wnd, 10, 60, 400, 250, TRUE);
    pump(800);
    GetWindowRect(a_edit, &r);           /* the person clicks into the host first */
    click((r.left + r.right) / 2, (r.top + r.bottom) / 2);
    pump(800);
    fprintf(out, "before-focus=%s\n", focus_of(a_wnd) == a_edit && GetForegroundWindow() == a_wnd ? "host-edit" : "other");
    GetWindowRect(b_wnd, &r);
    click((r.left + r.right) / 2, (r.top + r.bottom) / 2);
    pump(800);
    fprintf(out, "after-embedded-click foreground=%s focus=%s\n",
            GetForegroundWindow() == b_wnd ? "embedded" : GetForegroundWindow() == a_wnd ? "host" : "other",
            focus_of(b_wnd) == b_wnd ? "embedded" : focus_of(b_wnd) == a_edit ? "host-edit" : "other");
    GetWindowRect(a_edit, &r);
    click((r.left + r.right) / 2, (r.top + r.bottom) / 2);
    pump(800);
    fprintf(out, "after-host-click foreground=%s\n", GetForegroundWindow() == a_wnd ? "host" : GetForegroundWindow() == b_wnd ? "embedded" : "other");
    fprintf(out, "done=1\n");
    fclose(out);
    return 0;
}
