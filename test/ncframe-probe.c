/* ncframe-probe.c (wine-sg 8467, ledger i1515): what a program paints over its title bar through
 * GetWindowDC is not seen, as on Windows, where DWM draws the frame over it. Java SWT shells with a
 * menu bar fill all of the window outside the client area and the menu bar on WM_NCPAINT and
 * WM_NCACTIVATE; Angry IP Scanner's title bar was a blank strip.
 *   ncframe-probe.exe OUTFILE
 * Window 1 does what SWT does, in red. Window 2 does the same after turning DWM's frame off
 * (DWMWA_NCRENDERING_POLICY = DWMNCRP_DISABLED), so its paint must show, as on Windows. Read back
 * through a DC that leaves nothing out: the red pixels in the title bar band and in the menu bar. */
#include <windows.h>
#include <dwmapi.h>
#include <stdio.h>

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    LRESULT ret = DefWindowProcW(h, m, w, l);
    if (m == WM_NCPAINT || m == WM_NCACTIVATE)
    {
        /* as SWT's Shell.fillUnpaintedRegionInShellWindow: everything but the client area and the menu bar */
        RECT wr, cr, mr;
        MENUBARINFO mbi = { sizeof(mbi) };
        POINT pt = { 0, 0 };
        HRGN rgn, sub;
        HDC dc;
        HBRUSH red = CreateSolidBrush(RGB(255, 0, 0));
        GetWindowRect(h, &wr);
        GetClientRect(h, &cr);
        ClientToScreen(h, &pt);
        OffsetRect(&cr, pt.x - wr.left, pt.y - wr.top);
        rgn = CreateRectRgn(0, 0, wr.right - wr.left, wr.bottom - wr.top);
        sub = CreateRectRgnIndirect(&cr);
        CombineRgn(rgn, rgn, sub, RGN_DIFF);
        DeleteObject(sub);
        if (GetMenuBarInfo(h, OBJID_MENU, 0, &mbi))
        {
            mr = mbi.rcBar;
            OffsetRect(&mr, -wr.left, -wr.top);
            sub = CreateRectRgnIndirect(&mr);
            CombineRgn(rgn, rgn, sub, RGN_DIFF);
            DeleteObject(sub);
        }
        dc = GetWindowDC(h);
        SelectClipRgn(dc, rgn);
        SelectObject(dc, red);
        PatBlt(dc, 0, 0, wr.right - wr.left, wr.bottom - wr.top, PATCOPY);
        ReleaseDC(h, dc);
        DeleteObject(rgn);
        DeleteObject(red);
    }
    if (m == WM_APP)   /* a red line straight through the menu bar, as SWT's overpaintMenuBorder draws its border */
    {
        MENUBARINFO mbi = { sizeof(mbi) };
        RECT wr;
        HDC dc = GetWindowDC(h);
        HPEN pen = CreatePen(PS_SOLID, 3, RGB(255, 0, 0));
        GetWindowRect(h, &wr);
        GetMenuBarInfo(h, OBJID_MENU, 0, &mbi);
        SelectObject(dc, pen);
        MoveToEx(dc, mbi.rcBar.left - wr.left, (mbi.rcBar.top + mbi.rcBar.bottom) / 2 - wr.top, NULL);
        LineTo(dc, mbi.rcBar.right - wr.left, (mbi.rcBar.top + mbi.rcBar.bottom) / 2 - wr.top);
        ReleaseDC(h, dc);
        DeleteObject(pen);
    }
    return ret;
}

/* a window that takes its title bar into its client area (WM_NCCALCSIZE), as custom title bars do,
 * and paints its own title there through GetWindowDC: DWM draws nothing over a client area */
static LRESULT CALLBACK client_proc(HWND h, UINT m, WPARAM w, LPARAM l)
{
    if (m == WM_NCCALCSIZE && w)
    {
        NCCALCSIZE_PARAMS *p = (NCCALCSIZE_PARAMS *)l;
        LONG top = p->rgrc[0].top;
        LRESULT ret = DefWindowProcW(h, m, w, l);
        p->rgrc[0].top = top;
        return ret;
    }
    if (m == WM_APP)
    {
        RECT wr, r;
        HDC dc = GetWindowDC(h);
        HBRUSH red = CreateSolidBrush(RGB(255, 0, 0));
        GetWindowRect(h, &wr);
        SetRect(&r, 0, 0, wr.right - wr.left, 24);
        FillRect(dc, &r, red);
        ReleaseDC(h, dc);
        DeleteObject(red);
    }
    return DefWindowProcW(h, m, w, l);
}

static void pump(DWORD ms)
{
    MSG msg; DWORD t = GetTickCount();
    while (GetTickCount() - t < ms) { while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg); Sleep(20); }
}

/* red pixels in [top, bottom) of the window, through an unclipped DC */
static int red_in(HWND h, int top, int bottom)
{
    RECT wr;
    int x, y, n = 0;
    HDC dc = GetDCEx(h, 0, DCX_WINDOW | DCX_CACHE);
    GetWindowRect(h, &wr);
    for (y = top; y < bottom; y++)
        for (x = 0; x < wr.right - wr.left; x += 2)
            if (GetPixel(dc, x, y) == RGB(255, 0, 0)) n++;
    ReleaseDC(h, dc);
    return n;
}

static void report(FILE *out, const char *name, HWND h)
{
    RECT wr;
    POINT pt = { 0, 0 };
    MENUBARINFO mbi = { sizeof(mbi) };
    TITLEBARINFO tbi = { sizeof(tbi) };
    GetWindowRect(h, &wr);
    ClientToScreen(h, &pt);
    GetMenuBarInfo(h, OBJID_MENU, 0, &mbi);
    GetTitleBarInfo(h, &tbi);
    /* the title bar: from the window's top to the top of the menu bar, less the frame's top edge */
    fprintf(out, "%s caption-red=%d menubar-red=%d caption-px=%ld\n", name,
            red_in(h, 4, mbi.rcBar.top - wr.top - 1), red_in(h, mbi.rcBar.top - wr.top, mbi.rcBar.bottom - wr.top),
            (long)(mbi.rcBar.top - wr.top));
}

int main(int argc, char **argv)
{
    WNDCLASSW wc = { 0 };
    HMENU menu;
    HWND w1, w2;
    DWORD policy = DWMNCRP_DISABLED;
    FILE *out;
    if (argc < 2 || !(out = fopen(argv[1], "w"))) return 2;
    wc.lpfnWndProc = proc; wc.lpszClassName = L"SgNcFrame"; wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    RegisterClassW(&wc);
    menu = CreateMenu(); AppendMenuW(menu, MF_STRING, 1, L"Scan"); AppendMenuW(menu, MF_STRING, 2, L"Help");
    w1 = CreateWindowW(L"SgNcFrame", L"SWT-like shell with a menu bar", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                       20, 20, 460, 300, NULL, menu, NULL, NULL);
    menu = CreateMenu(); AppendMenuW(menu, MF_STRING, 1, L"Scan");
    w2 = CreateWindowW(L"SgNcFrame", L"DWM frame turned off", WS_OVERLAPPEDWINDOW, 500, 20, 460, 300, NULL, menu, NULL, NULL);
    DwmSetWindowAttribute(w2, DWMWA_NCRENDERING_POLICY, &policy, sizeof(policy));
    ShowWindow(w2, SW_SHOWNOACTIVATE);
    pump(600);
    SetForegroundWindow(w1);                  /* WM_NCACTIVATE both ways */
    pump(400);
    RedrawWindow(w1, NULL, NULL, RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
    RedrawWindow(w2, NULL, NULL, RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
    SendMessageW(w1, WM_APP, 0, 0);
    pump(400);
    report(out, "shell", w1);
    report(out, "ncrp-disabled", w2);
    {
        WNDCLASSW wc3 = { 0 };
        HWND w3;
        wc3.lpfnWndProc = client_proc; wc3.lpszClassName = L"SgNcClient"; wc3.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
        RegisterClassW(&wc3);
        w3 = CreateWindowW(L"SgNcClient", L"own title bar", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 20, 360, 460, 200, NULL, NULL, NULL, NULL);
        SetWindowPos(w3, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
        pump(400);
        SendMessageW(w3, WM_APP, 0, 0);
        pump(200);
        fprintf(out, "own-titlebar top-red=%d\n", red_in(w3, 4, 20));
    }
    fprintf(out, "done=1\n");
    fclose(out);
    return 0;
}
