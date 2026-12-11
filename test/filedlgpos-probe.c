/* filedlgpos-probe: a window at 400,250 (500x350) opens GetOpenFileName (the explorer-style dialog,
 * as the SG Store's "Install from a file"); prints where the dialog came up and the owner's centre
 * (test/filedlgpos-gate.sh). SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <commdlg.h>
#include <stdio.h>

static HWND owner;

static void CALLBACK check(HWND hwnd, UINT msg, UINT_PTR id, DWORD t)
{
    HWND dlg = GetLastActivePopup(owner);
    RECT r, o;
    (void)hwnd; (void)msg; (void)t;
    if (!dlg || dlg == owner) return;
    KillTimer(NULL, id);
    GetWindowRect(dlg, &r);
    GetWindowRect(owner, &o);
    printf("dialog=%ld,%ld,%ld,%ld owner_centre=%ld,%ld dialog_centre=%ld,%ld\n", r.left, r.top, r.right, r.bottom,
           (o.left + o.right) / 2, (o.top + o.bottom) / 2, (r.left + r.right) / 2, (r.top + r.bottom) / 2);
    fflush(stdout);
    PostMessageW(dlg, WM_COMMAND, IDCANCEL, 0);
}

int wmain(void)
{
    WCHAR file[MAX_PATH] = L"";
    OPENFILENAMEW ofn = { sizeof(ofn) };
    owner = CreateWindowW(L"STATIC", L"Owner", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 400, 250, 500, 350, NULL, NULL, NULL, NULL);
    ofn.hwndOwner = owner;
    ofn.lpstrFilter = L"All files\0*.*\0";
    ofn.lpstrFile = file;
    ofn.nMaxFile = MAX_PATH;
    ofn.lpstrTitle = L"Install from a file";
    ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY;
    SetTimer(NULL, 0, 500, check);
    OleInitialize(NULL);
    GetOpenFileNameW(&ofn);
    return 0;
}
