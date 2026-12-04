/* test/menubmp-gate.sh (patches/sg/8339): a popup menu where one item has a bitmap beside its text
 * (MIIM_BITMAP, as a shell extension's item) shows every item's text to the right of the bitmaps'
 * column, so the menu must be wider by that column. Prints the width of a menu of long text items,
 * then of the same menu with a short item with a 24-pixel bitmap added. */
#include <windows.h>
#include <stdio.h>

static HMENU shown;
static HWND owner;
static int width;

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_TIMER && wp == 5)
    {
        RECT r;
        KillTimer(hwnd, 5);
        if (GetMenuItemRect(hwnd, shown, 0, &r)) width = r.right - r.left;
        EndMenu();
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static int menu_width(BOOL with_bitmap, HBITMAP bmp)
{
    MENUITEMINFOW mi = { sizeof(mi) };
    HMENU menu = CreatePopupMenu();

    AppendMenuW(menu, MF_STRING, 1, L"Open");
    AppendMenuW(menu, MF_STRING, 2, L"New folder with selection, a long item text");
    AppendMenuW(menu, MF_STRING, 3, L"Properties");
    if (with_bitmap)
    {
        mi.fMask = MIIM_STRING | MIIM_ID | MIIM_BITMAP;
        mi.wID = 4;
        mi.dwTypeData = (WCHAR *)L"Merge";
        mi.hbmpItem = bmp;
        InsertMenuItemW(menu, 1, TRUE, &mi);
    }
    shown = menu;
    width = 0;
    SetTimer(owner, 5, 300, NULL);
    TrackPopupMenu(menu, TPM_RETURNCMD, 100, 100, 0, owner, NULL);
    DestroyMenu(menu);
    return width;
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    HBITMAP bmp;
    HDC dc;
    int plain, with;

    wc.lpfnWndProc = proc;
    wc.lpszClassName = L"menubmp";
    RegisterClassW(&wc);
    owner = CreateWindowW(L"menubmp", L"menubmp", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 300, 200, 0, 0, 0, 0);
    SetForegroundWindow(owner);
    dc = GetDC(0);
    bmp = CreateCompatibleBitmap(dc, 24, 16);
    ReleaseDC(0, dc);

    plain = menu_width(FALSE, bmp);
    with = menu_width(TRUE, bmp);
    printf("plain %d with %d\n", plain, with);
    if (plain > 0 && with - plain >= 24)
        printf("PASS  a bitmap's column widens the menu by its width (%d -> %d)\n", plain, with);
    else
        printf("FAIL  the menu did not widen for the bitmap's column (%d -> %d): its longest text is cut off\n", plain, with);
    printf("RESULT: %s\n", plain > 0 && with - plain >= 24 ? "PASS" : "FAIL");
    return 0;
}
