/* File Properties' Details and Previous Versions pages (patches/sg/8318, 8319; ledger i1315), run
 * by test/propdetails-gate.sh: propdetails-probe PATH opens the Properties of PATH, prints
 * "tab=<text>" for each page, each Details row as "row=<property>|<value>", and "versions=none"
 * when Previous Versions says there are none (its list empty). */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <stdio.h>

#define IDC_DETAILS_LIST  13040
#define IDC_VERSIONS_LIST 13041
#define IDC_VERSIONS_NONE 13042

static void out(const char *fmt, const WCHAR *a, const WCHAR *b)
{
    char x[512], y[512];
    WideCharToMultiByte(CP_UTF8, 0, a, -1, x, sizeof(x), NULL, NULL);
    WideCharToMultiByte(CP_UTF8, 0, b ? b : L"", -1, y, sizeof(y), NULL, NULL);
    printf(fmt, x, y);
}

static HWND page_named(HWND sheet, const WCHAR *name)
{
    HWND tab = PropSheet_GetTabControl(sheet);
    int i, n = TabCtrl_GetItemCount(tab);
    for (i = 0; i < n; i++)
    {
        WCHAR text[64] = L"";
        TCITEMW item = { TCIF_TEXT };
        item.pszText = text; item.cchTextMax = 64;
        TabCtrl_GetItem(tab, i, &item);
        if (!wcscmp(text, name)) { PropSheet_SetCurSel(sheet, NULL, i); Sleep(300); return PropSheet_IndexToHwnd(sheet, i); }
    }
    return NULL;
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR title[MAX_PATH + 16], *name;
    HWND sheet = NULL, tab, page, list;
    int i, n;

    if (argc < 2) return 2;
    CoInitialize(NULL);
    name = wcsrchr(argv[1], '\\'); name = name ? name + 1 : argv[1];
    swprintf(title, ARRAYSIZE(title), L"%ls Properties", name);
    if (!SHObjectProperties(NULL, SHOP_FILEPATH, argv[1], NULL)) { printf("noprops\n"); return 1; }
    for (i = 0; i < 100 && !(sheet = FindWindowW(L"#32770", title)); i++) Sleep(100);
    if (!sheet) { printf("nosheet\n"); return 1; }
    Sleep(500);
    tab = PropSheet_GetTabControl(sheet);
    n = TabCtrl_GetItemCount(tab);
    for (i = 0; i < n; i++)
    {
        WCHAR text[64] = L"";
        TCITEMW item = { TCIF_TEXT };
        item.pszText = text; item.cchTextMax = 64;
        TabCtrl_GetItem(tab, i, &item);
        out("tab=%s%s\n", text, NULL);
    }
    if ((page = page_named(sheet, L"Details")) && (list = GetDlgItem(page, IDC_DETAILS_LIST)))
    {
        n = SendMessageW(list, LVM_GETITEMCOUNT, 0, 0);
        for (i = 0; i < n; i++)
        {
            WCHAR prop[128] = L"", value[256] = L"";
            LVITEMW item = { 0 };
            item.pszText = prop; item.cchTextMax = 128; item.iSubItem = 0;
            SendMessageW(list, LVM_GETITEMTEXTW, i, (LPARAM)&item);
            item.pszText = value; item.cchTextMax = 256; item.iSubItem = 1;
            SendMessageW(list, LVM_GETITEMTEXTW, i, (LPARAM)&item);
            out("row=%s|%s\n", prop, value);
        }
    }
    if ((page = page_named(sheet, L"Previous Versions")) &&
        IsWindowVisible(GetDlgItem(page, IDC_VERSIONS_NONE)) && !SendDlgItemMessageW(page, IDC_VERSIONS_LIST, LVM_GETITEMCOUNT, 0, 0))
        printf("versions=none\n");
    fflush(stdout);
    PostMessageW(sheet, WM_CLOSE, 0, 0);
    Sleep(300);
    return 0;
}
