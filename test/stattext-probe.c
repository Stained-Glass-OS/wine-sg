/* stattext-probe OUT: a plain dialog whose procedure answers WM_CTLCOLORSTATIC with the dialog's
 * brush alone (transparent, no text colour of its own), as Steam's updater's does; it writes its
 * label's screen rectangle to OUT (test/stattext-gate.sh). Built with a common controls 6 manifest
 * (comctl32's static) and without one (user32's). SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>

static char out[MAX_PATH];

static INT_PTR CALLBACK dlgproc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    switch (m) {
    case WM_INITDIALOG: SetTimer(h, 1, 2000, NULL); return TRUE;
    case WM_CTLCOLORSTATIC:
        SetBkMode((HDC)w, TRANSPARENT);
        return (INT_PTR)GetSysColorBrush(COLOR_BTNFACE);
    case WM_TIMER: {
        RECT r; FILE *f;
        KillTimer(h, 1);
        GetWindowRect(GetDlgItem(h, 1002), &r);
        if ((f = fopen(out, "w"))) { fprintf(f, "%ld,%ld,%ld,%ld\n", r.left, r.top, r.right, r.bottom); fclose(f); }
        return TRUE;
    }
    case WM_CLOSE: EndDialog(h, 0); return TRUE;
    }
    return FALSE;
}

int wmain(int argc, WCHAR **argv)
{
    if (argc < 2) return 2;
    WideCharToMultiByte(CP_ACP, 0, argv[1], -1, out, sizeof(out), NULL, NULL);
    InitCommonControls();
    DialogBoxParamW(GetModuleHandleW(0), MAKEINTRESOURCEW(100), NULL, dlgproc, 0);
    return 0;
}
