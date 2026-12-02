/* A window made its thread's active one while another program's window was in front, then given the
 * foreground (patches/sg/8321; ledger i1414), run by test/fgcaption-gate.sh: its caption must turn
 * active (WM_NCACTIVATE TRUE), as on Windows.
 *   fgcaption-probe.exe [cross]  the program in front; starts the other (cross: and brings it forward
 *                                itself, as the taskbar does; else the other takes the foreground)
 *   fgcaption-probe.exe late|latecross   the other program */
#include <windows.h>
#include <stdio.h>

static HWND late;
static volatile LONG ncactivate_true, nc_state = -1;

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_NCACTIVATE && hwnd == late)
    {
        nc_state = wp != 0;   /* the caption as drawn: the last WM_NCACTIVATE */
        if (wp) InterlockedIncrement(&ncactivate_true);
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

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

static void report(const char *when)
{
    printf("%s: foreground=%s caption=%s ncactivate=%ld\n", when, GetForegroundWindow() == late ? "late" : "other",
           nc_state == 1 ? "active" : "inactive", ncactivate_true);
    fflush(stdout);
}

int wmain(int argc, WCHAR **argv)
{
    WNDCLASSW wc = { 0 };
    HANDLE ready = CreateEventW(NULL, FALSE, FALSE, L"sgfgcap-ready");
    HANDLE done = CreateEventW(NULL, FALSE, FALSE, L"sgfgcap-done");
    DWORD i;

    wc.lpfnWndProc = proc;
    wc.lpszClassName = L"fgcap";
    RegisterClassW(&wc);
    if (argc > 1 && !wcsncmp(argv[1], L"late", 4))
    {
        late = CreateWindowW(L"fgcap", L"sg late window", WS_OVERLAPPEDWINDOW, 300, 100, 300, 200, 0, 0, 0, 0);
        ShowWindow(late, SW_SHOWNOACTIVATE);
        SetActiveWindow(late);   /* its thread's active window, the other program in front (not refused) */
        pump(500);
        ncactivate_true = 0;
        report("before");
        SetEvent(ready);
        for (i = 0; i < 300 && WaitForSingleObject(done, 0) == WAIT_TIMEOUT; i++) pump(20);
        if (!argv[1][4]) SetForegroundWindow(late);   /* its own thread takes the foreground (as the display server's focus does) */
        pump(500);
        report("after");
        return 0;
    }
    else
    {
        WCHAR cmd[MAX_PATH + 16], self[MAX_PATH];
        STARTUPINFOW si = { sizeof(si) };
        PROCESS_INFORMATION pi;
        HWND front = CreateWindowW(L"fgcap", L"front", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 300, 200, 0, 0, 0, 0);
        HWND other = NULL;

        SetForegroundWindow(front);
        pump(300);
        GetModuleFileNameW(NULL, self, MAX_PATH);
        swprintf(cmd, ARRAYSIZE(cmd), L"\"%ls\" %ls", self, argc > 1 ? L"latecross" : L"late");
        CreateProcessW(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi);
        while (MsgWaitForMultipleObjects(1, &ready, FALSE, 10000, QS_ALLINPUT) == WAIT_OBJECT_0 + 1) pump(10);
        other = FindWindowW(L"fgcap", L"sg late window");
        AllowSetForegroundWindow(pi.dwProcessId);
        if (argc > 1) SetForegroundWindow(other);   /* another program brings it forward */
        SetEvent(done);
        WaitForSingleObject(pi.hProcess, 10000);
        return 0;
    }
}
