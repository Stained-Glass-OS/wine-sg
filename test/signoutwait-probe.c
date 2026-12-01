/* signoutwait-probe.c (patches/sg/8803 (gate signoutwait-gate.sh)): programs that do not answer while the session ends.
 *   signoutwait-probe hidden     a hidden top-level window, never pumped (as the Linux notifications host was)
 *   signoutwait-probe visible    a visible window "Hung Gate Window", never pumped
 *   signoutwait-probe dialog     wineboot's "Waiting for Program": prints its text, then presses Terminate */
#include <windows.h>
#include <stdio.h>

static HWND make(const WCHAR *title, BOOL visible)
{
    WNDCLASSW wc = {0};
    HWND hwnd;
    MSG msg;
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"SgEndTaskGate";
    RegisterClassW(&wc);
    hwnd = CreateWindowExW(0, L"SgEndTaskGate", title, WS_OVERLAPPEDWINDOW, 50, 50, 300, 200, NULL, NULL, wc.hInstance, NULL);
    if (visible) ShowWindow(hwnd, SW_SHOW);
    while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);   /* shown, then never again */
    return hwnd;
}

int wmain(int argc, WCHAR **argv)
{
    if (argc < 2) return 2;
    if (!lstrcmpW(argv[1], L"hidden")) { make(L"hidden gate", FALSE); printf("READY\n"); fflush(stdout); Sleep(INFINITE); }
    if (!lstrcmpW(argv[1], L"visible")) { make(L"Hung Gate Window", TRUE); printf("READY\n"); fflush(stdout); Sleep(INFINITE); }
    if (!lstrcmpW(argv[1], L"dialog"))
    {
        WCHAR text[512] = L"";
        HWND dlg = NULL;
        int i;
        for (i = 0; i < 60 && !dlg; i++) { dlg = FindWindowW(NULL, L"Waiting for Program"); if (!dlg) Sleep(500); }
        if (!dlg) { printf("dialog=none\n"); return 1; }
        GetDlgItemTextW(dlg, 3, text, ARRAYSIZE(text));
        printf("dialog=%ls\n", text);
        fflush(stdout);
        PostMessageW(dlg, WM_COMMAND, MAKEWPARAM(IDOK, BN_CLICKED), (LPARAM)GetDlgItem(dlg, IDOK));
        return 0;
    }
    return 2;
}
