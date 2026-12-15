/* topband-probe.c (wine-sg 8470, ledger i1516): SetWindowPos without SWP_NOACTIVATE on a window that is
 * already at the top of its band -- the highest window that is not topmost, under a topmost one -- does
 * not move it and sends no WM_WINDOWPOSCHANGED, as on Windows. Under one that is not topmost, it moves
 * and is told. UltraVNC's viewer sizes its window again from WM_WINDOWPOSCHANGED and never left.
 *   topband-probe.exe OUTFILE   ->  "at-top changed=N" and "under-other changed=N" */
#include <windows.h>
#include <stdio.h>

static int changed;

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    if (m == WM_WINDOWPOSCHANGED) changed++;
    return DefWindowProcW(h, m, w, l);
}

int main(int argc, char **argv)
{
    WNDCLASSW wc = { 0 };
    HWND top, win, other;
    FILE *out;
    MSG msg;
    if (argc < 2 || !(out = fopen(argv[1], "w"))) return 2;
    wc.lpfnWndProc = proc; wc.lpszClassName = L"SgTopBand";
    RegisterClassW(&wc);
    top = CreateWindowExW(WS_EX_TOPMOST, L"SgTopBand", L"topmost", WS_POPUP | WS_VISIBLE, 0, 0, 50, 50, NULL, NULL, NULL, NULL);
    other = CreateWindowW(L"SgTopBand", L"other", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 300, 100, 200, 150, NULL, NULL, NULL, NULL);
    win = CreateWindowW(L"SgTopBand", L"viewer", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 100, 100, 200, 150, NULL, NULL, NULL, NULL);
    SetWindowPos(win, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);   /* top of the band */
    while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
    fprintf(out, "prev-is-topmost=%d\n", GetWindow(win, GW_HWNDPREV) && (GetWindowLongW(GetWindow(win, GW_HWNDPREV), GWL_EXSTYLE) & WS_EX_TOPMOST) ? 1 : 0);
    changed = 0;
    SetWindowPos(win, NULL, 0, 0, 200, 150, SWP_NOMOVE | SWP_NOZORDER);   /* as UltraVNC: same size, no SWP_NOACTIVATE */
    fprintf(out, "at-top changed=%d\n", changed);
    SetWindowPos(other, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    changed = 0;
    SetWindowPos(win, NULL, 0, 0, 200, 150, SWP_NOMOVE | SWP_NOZORDER);
    fprintf(out, "under-other changed=%d\n", changed);
    fprintf(out, "done=1\n");
    fclose(out);
    (void)top;
    return 0;
}
