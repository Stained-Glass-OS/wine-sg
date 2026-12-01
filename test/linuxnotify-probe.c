/* linuxnotify-gate.sh's helper (patches/sg/9512).
 *
 *   linuxnotify-probe toasts              the toasts on screen: toast=l,t,r,b a line
 *   linuxnotify-probe activate SEQ [ARGS] the notification centre's click on history entry SEQ
 *   linuxnotify-probe answers             rundll32's windows (the host's): answers=N hung=M -- each asked
 *                                         WM_NULL with a 3 s timeout, as signing out asks every window
 */
#include <windows.h>
#include <stdio.h>

static BOOL CALLBACK each(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    RECT rc;
    GetClassNameW(hwnd, cls, 64);
    if (!lstrcmpW(cls, L"WineToastNotification") && IsWindowVisible(hwnd))
    {
        GetWindowRect(hwnd, &rc);
        printf("toast=%ld,%ld,%ld,%ld\n", rc.left, rc.top, rc.right, rc.bottom);
        (*(int *)lp)++;
    }
    return TRUE;
}

static BOOL CALLBACK ask(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    DWORD_PTR res;
    int *counts = (int *)lp;
    GetClassNameW(hwnd, cls, 64);
    if (lstrcmpW(cls, L"class_rundll32")) return TRUE;
    if (SendMessageTimeoutW(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 3000, &res)) counts[0]++;
    else counts[1]++;
    return TRUE;
}

int wmain(int argc, WCHAR **argv)
{
    if (argc >= 2 && !lstrcmpW(argv[1], L"answers"))
    {
        int counts[2] = {0, 0};
        EnumWindows(ask, (LPARAM)counts);
        printf("answers=%d hung=%d\n", counts[0], counts[1]);
        return 0;
    }
    if (argc >= 2 && !lstrcmpW(argv[1], L"toasts"))
    {
        int n = 0;
        EnumWindows(each, (LPARAM)&n);
        printf("toasts=%d\n", n);
        return 0;
    }
    if (argc >= 3 && !lstrcmpW(argv[1], L"activate"))
    {
        HRESULT (WINAPI *activate)(DWORD, const WCHAR *) =
            (void *)GetProcAddress(LoadLibraryW(L"windows.ui.dll"), "SgActivateNotification");
        if (!activate) return 2;
        printf("hr=%#lx\n", activate(_wtoi(argv[2]), argc >= 4 ? argv[3] : NULL));
        return 0;
    }
    fprintf(stderr, "usage: linuxnotify-probe toasts | activate SEQ [ARGS]\n");
    return 1;
}
