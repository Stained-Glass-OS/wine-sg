/* tabpagetext-probe OUT: a property sheet whose page has a group box and a label (the page's dialog
 * texture, EnableThemeDialogTexture ETDT_ENABLETAB, as every property sheet page); it writes the
 * label's screen rectangle to OUT (test/tabpagetext-gate.sh). SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <commctrl.h>
#include <prsht.h>
#include <stdio.h>

static char out[MAX_PATH];

static INT_PTR CALLBACK pageproc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    if (m == WM_INITDIALOG) SetTimer(h, 1, 2000, NULL);
    if (m == WM_TIMER) {
        RECT r; FILE *f;
        KillTimer(h, 1);
        GetWindowRect(GetDlgItem(h, 1002), &r);
        if ((f = fopen(out, "w"))) { fprintf(f, "%ld,%ld,%ld,%ld\n", r.left, r.top, r.right, r.bottom); fclose(f); }
    }
    return FALSE;
}

int wmain(int argc, WCHAR **argv)
{
    PROPSHEETPAGEW p = { sizeof(p) };
    PROPSHEETHEADERW hd = { sizeof(hd) };
    if (argc < 2) return 2;
    WideCharToMultiByte(CP_ACP, 0, argv[1], -1, out, sizeof(out), NULL, NULL);
    InitCommonControls();
    p.hInstance = GetModuleHandleW(0); p.pszTemplate = MAKEINTRESOURCEW(100); p.pfnDlgProc = pageproc;
    hd.dwFlags = PSH_PROPSHEETPAGE | PSH_NOAPPLYNOW; hd.pszCaption = L"Sheet"; hd.nPages = 1; hd.ppsp = &p;
    PropertySheetW(&hd);
    return 0;
}
