/* A file's or folder's Properties, General page (patches/sg/8315, 8317; ledger i1315), run by
 * test/propgeneral-gate.sh:
 *   propgeneral-probe PATH            prints the General page's "size=", "disksize=", "openwith=",
 *                                     "contains=" (after waiting for a folder's count to settle)
 *   propgeneral-probe PATH advanced   Advanced...: unticks archiving and indexing, OK, Apply; prints
 *                                     "attrs=0x..." (GetFileAttributes) afterwards */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <stdio.h>

#define IDC_FPROP_PROG_NAME 13006
#define IDC_FPROP_SIZE      13011
#define IDC_FPROP_DISKSIZE  13023
#define IDC_FPROP_CONTAINS  13025
#define IDC_FPROP_ADVANCED  13026
#define IDC_ADV_ARCHIVE     13032
#define IDC_ADV_INDEX       13033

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
    WCHAR title[MAX_PATH + 16], *name, last[256] = L"", now[256];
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
    if (argc > 2 && !wcscmp(argv[2], L"advanced"))
    {
        HWND adv = NULL;
        PostMessageW(GetDlgItem(page, IDC_FPROP_ADVANCED), BM_CLICK, 0, 0);
        for (i = 0; i < 100 && !(adv = FindWindowW(L"#32770", L"Advanced Attributes")); i++) Sleep(100);
        if (!adv) { printf("noadvanced\n"); return 1; }
        printf("archive=%d index=%d\n", IsDlgButtonChecked(adv, IDC_ADV_ARCHIVE), IsDlgButtonChecked(adv, IDC_ADV_INDEX));
        CheckDlgButton(adv, IDC_ADV_ARCHIVE, BST_UNCHECKED);
        CheckDlgButton(adv, IDC_ADV_INDEX, BST_UNCHECKED);
        SendMessageW(adv, WM_COMMAND, IDOK, 0);
        Sleep(300);
        PropSheet_PressButton(sheet, PSBTN_APPLYNOW);
        Sleep(500);
        printf("attrs=%#lx\n", GetFileAttributesW(argv[1]));
        fflush(stdout);
        PostMessageW(sheet, WM_CLOSE, 0, 0);
        return 0;
    }
    /* a folder's count settles: the same text twice, half a second apart */
    for (i = 0; i < 40; i++)
    {
        now[0] = 0;
        GetDlgItemTextW(page, IDC_FPROP_CONTAINS, now, ARRAYSIZE(now));
        if (i && !wcscmp(now, last)) break;
        lstrcpyW(last, now);
        Sleep(500);
    }
    out("size", page, IDC_FPROP_SIZE);
    out("disksize", page, IDC_FPROP_DISKSIZE);
    out("openwith", page, IDC_FPROP_PROG_NAME);
    out("contains", page, IDC_FPROP_CONTAINS);
    fflush(stdout);
    PostMessageW(sheet, WM_CLOSE, 0, 0);
    Sleep(300);
    return 0;
}
