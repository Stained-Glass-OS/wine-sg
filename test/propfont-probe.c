/* propfont-probe: a property sheet whose pages all ask for the shell font
 * (DS_SHELLFONT, DIALOGEX, "MS Shell Dlg 2") takes it for its frame, as
 * Windows' property sheet manager does (8386), so the pages fit in it. With
 * the frame in MS Shell Dlg (another font here) WinRAR's "Archive name and
 * parameters" pages overflowed the sheet: their right-hand controls were cut.
 * A sheet with a classic page (DIALOG) keeps MS Shell Dlg.
 * Prints name=value lines; see test/propfont-gate.sh.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <commctrl.h>
#include <prsht.h>
#include <stdio.h>
#include <string.h>

static WORD *put_str(WORD *p, const WCHAR *s) { while ((*p++ = *s++)); return p; }
static WORD *align4(WORD *p) { return (WORD *)(((ULONG_PTR)p + 3) & ~(ULONG_PTR)3); }

/* a DIALOGEX page 288x200 DLUs with a button whose right edge is at 284 */
static void *page_ex(DWORD style)
{
    static DWORD buf[512];
    WORD *p = (WORD *)buf;
    memset(buf, 0, sizeof(buf));
    *p++ = 1; *p++ = 0xffff;            /* dlgVer, signature */
    *(DWORD *)p = 0; p += 2;            /* help id */
    *(DWORD *)p = 0; p += 2;            /* ex style */
    *(DWORD *)p = style; p += 2;        /* style */
    *p++ = 1;                           /* items */
    *p++ = 0; *p++ = 0; *p++ = 288; *p++ = 200;
    *p++ = 0; *p++ = 0;                 /* menu, class */
    p = put_str(p, L"Page");
    *p++ = 8; *p++ = FW_NORMAL; *p++ = 0;  /* point, weight, italic+charset */
    p = put_str(p, L"MS Shell Dlg 2");
    p = align4(p);
    *(DWORD *)p = 0; p += 2;            /* help id */
    *(DWORD *)p = 0; p += 2;            /* ex style */
    *(DWORD *)p = WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON; p += 2;
    *p++ = 230; *p++ = 4; *p++ = 54; *p++ = 14;
    *(DWORD *)p = 1001; p += 2;         /* id */
    *p++ = 0xffff; *p++ = 0x0080;       /* Button */
    p = put_str(p, L"&Browse...");
    *p++ = 0;                           /* no creation data */
    return buf;
}

static INT_PTR CALLBACK page_proc(HWND h, UINT m, WPARAM w, LPARAM l) { return m == WM_INITDIALOG; }

static void run(const char *tag, DWORD style)
{
    PROPSHEETPAGEW psp = { sizeof(psp) };
    PROPSHEETHEADERW psh = { sizeof(psh) };
    HPROPSHEETPAGE pages[1];
    HWND sheet, page, button, tab;
    RECT rb, rp, rt;
    LOGFONTW lf = {0};
    HFONT f;

    psp.dwFlags = PSP_DLGINDIRECT;
    psp.pResource = page_ex(style);
    psp.pfnDlgProc = page_proc;
    pages[0] = CreatePropertySheetPageW(&psp);
    psh.dwFlags = PSH_MODELESS;
    psh.pszCaption = L"propfont";
    psh.nPages = 1;
    psh.phpage = pages;
    sheet = (HWND)PropertySheetW(&psh);
    if (!sheet || sheet == (HWND)-1) { printf("%s_sheet=0\n", tag); return; }
    page = (HWND)SendMessageW(sheet, PSM_GETCURRENTPAGEHWND, 0, 0);
    button = GetDlgItem(page, 1001);
    tab = (HWND)SendMessageW(sheet, PSM_GETTABCONTROL, 0, 0);
    GetWindowRect(button, &rb); GetWindowRect(page, &rp); GetWindowRect(tab, &rt);
    if ((f = (HFONT)SendMessageW(sheet, WM_GETFONT, 0, 0))) GetObjectW(f, sizeof(lf), &lf);
    printf("%s_frame_font=%ls\n", tag, lf.lfFaceName);
    printf("%s_fits=%d (button right %ld, page right %ld, tab right %ld)\n", tag,
           rb.right <= rp.right && rp.right <= rt.right, rb.right, rp.right, rt.right);
    DestroyWindow(sheet);
}

int main(void)
{
    INITCOMMONCONTROLSEX icc = { sizeof(icc), ICC_TAB_CLASSES };
    InitCommonControlsEx(&icc);
    run("shell", DS_SHELLFONT | WS_CHILD | WS_CAPTION);
    run("classic", DS_SETFONT | WS_CHILD | WS_CAPTION);
    printf("done=1\n");
    return 0;
}
