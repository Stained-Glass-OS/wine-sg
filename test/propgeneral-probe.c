/* A file's Properties, General page (patches/sg/8315; ledger i1315), run by
 * test/propgeneral-gate.sh: propgeneral-probe PATH opens the Properties of PATH
 * (SHObjectProperties) and prints the General page's "size=", "disksize=" and "openwith=". */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <stdio.h>

#define IDC_FPROP_PROG_NAME 13006
#define IDC_FPROP_SIZE      13011
#define IDC_FPROP_DISKSIZE  13023

static void out(const char *key, HWND page, int id)
{
    WCHAR text[256] = L"";
    char buf[512];
    GetDlgItemTextW(page, id, text, ARRAYSIZE(text));
    WideCharToMultiByte(CP_UTF8, 0, text, -1, buf, sizeof(buf), NULL, NULL);
    printf("%s=%s\n", key, buf);
}

int wmain(int argc, WCHAR **argv)
{
    WCHAR title[MAX_PATH + 16], *name;
    HWND sheet = NULL, page;
    int i;

    if (argc < 2) return 2;
    CoInitialize(NULL);
    name = wcsrchr(argv[1], '\\'); name = name ? name + 1 : argv[1];
    swprintf(title, ARRAYSIZE(title), L"%ls Properties", name);
    if (!SHObjectProperties(NULL, SHOP_FILEPATH, argv[1], NULL)) { printf("noprops\n"); return 1; }
    for (i = 0; i < 100 && !(sheet = FindWindowW(L"#32770", title)); i++) Sleep(100);
    if (!sheet) { printf("nosheet\n"); return 1; }
    Sleep(500);
    page = PropSheet_IndexToHwnd(sheet, 0);
    out("size", page, IDC_FPROP_SIZE);
    out("disksize", page, IDC_FPROP_DISKSIZE);
    out("openwith", page, IDC_FPROP_PROG_NAME);
    fflush(stdout);
    PostMessageW(sheet, WM_CLOSE, 0, 0);
    Sleep(300);
    return 0;
}
